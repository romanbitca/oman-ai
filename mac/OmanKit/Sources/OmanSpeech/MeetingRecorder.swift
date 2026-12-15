#if os(macOS)
import AVFoundation
import Foundation
import OmanCore

/// Records a meeting: the microphone as the person's side, and the call app's sound as everyone else's, each into a
/// file of its own beside the database. The sound stays on the Mac, and is deleted once the transcript is saved.
@MainActor
public final class MeetingRecorder: MeetingRecording {
    /// In Application Support, beside the database: a folder for each meeting being recorded or waiting for its text.
    public static var defaultDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("oman/Recordings", isDirectory: true)
    }

    private let directory: URL
    private var activeID: UUID?
    private var microphone: MicrophoneCapture?
    private var you: MeetingTrack?
    private var others: MeetingTrack?
    /// A `CallSoundTap`, which exists from macOS 14.4.
    private var tap: AnyObject?
    private var sources: [String] = []
    private var watchTask: Task<Void, Never>?
    public private(set) var problem: String?

    public init(directory: URL = MeetingRecorder.defaultDirectory) {
        self.directory = directory
    }

    public var canRecord: Bool {
        if #available(macOS 14.4, *) { return true }
        return false
    }

    public var levels: MeetingLevels {
        MeetingLevels(you: you?.currentLevel ?? 0, others: others?.currentLevel ?? 0)
    }

    private func folder(of id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    /// The host clock, in seconds, which the call's sound is stamped with too.
    nonisolated static func now() -> TimeInterval {
        AVAudioTime.seconds(forHostTime: mach_absolute_time())
    }

    public func start(meetingID: UUID, soundSources: [String], keepsLiveAudio: Bool) throws {
        guard activeID == nil else { throw MeetingRecorderError.alreadyRecording }
        guard #available(macOS 14.4, *) else { throw MeetingRecorderError.needsNewerMacOS }
        let folder = folder(of: meetingID)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let start = Self.now()
        var problems: [String] = []

        do {
            let file = try MeetingAudioFile(creatingAt: folder.appendingPathComponent(Self.youFile))
            let track = MeetingTrack(file: file, startTime: start, keepsLive: keepsLiveAudio)
            let capture = MicrophoneCapture(
                targetFormat: SpeechAudio.format16k,
                keepsSound: false,
                onAudio: { buffer in
                    let length = Double(buffer.frameLength) / SpeechAudio.sampleRate
                    track.add(SpeechAudio.samples(of: buffer), heardAt: MeetingRecorder.now() - length)
                },
                onLevel: { level in track.setLevel(level) }
            )
            do {
                try capture.start()
            } catch {
                file.close()
                throw error
            }
            microphone = capture
            you = track
        } catch {
            problems.append("Your microphone isn't being recorded. \(Self.describe(error))")
        }

        do {
            let file = try MeetingAudioFile(creatingAt: folder.appendingPathComponent(Self.othersFile))
            let track = MeetingTrack(file: file, startTime: start, keepsLive: keepsLiveAudio)
            let tap = CallSoundTap(processes: AudioProcesses.objects(from: soundSources))
            do {
                try tap.start(into: track)
            } catch {
                file.close()
                throw error
            }
            self.tap = tap
            others = track
        } catch {
            problems.append("The call's sound isn't being recorded. \(Self.describe(error))")
        }

        guard you != nil || others != nil else {
            try? FileManager.default.removeItem(at: folder)
            throw MeetingRecorderError.nothingRecorded(problems.joined(separator: " "))
        }
        activeID = meetingID
        sources = soundSources
        problem = problems.first
        watchSources()
    }

    /// A call app can start new processes for its sound during a call, as a browser does when it restarts its audio,
    /// so the tap follows them. Until the app makes a sound at all, the tap takes everything the Mac plays.
    private func watchSources() {
        guard !sources.isEmpty else { return }
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                self.followSources()
            }
        }
    }

    private func followSources() {
        guard #available(macOS 14.4, *), let track = others, let current = tap as? CallSoundTap else { return }
        let processes = AudioProcesses.objects(from: sources)
        guard !processes.isEmpty, processes != current.processes else { return }
        current.stop()
        let next = CallSoundTap(processes: processes)
        do {
            try next.start(into: track)
            tap = next
        } catch {
            tap = nil
            problem = "The call's sound stopped being recorded. \(Self.describe(error))"
        }
    }

    public func takeLiveAudio(final: Bool) -> [MeetingSpeaker: MeetingAudioChunk] {
        var chunks: [MeetingSpeaker: MeetingAudioChunk] = [:]
        if let chunk = you?.takeLive(final: final) { chunks[.you] = chunk }
        if let chunk = others?.takeLive(final: final) { chunks[.others] = chunk }
        return chunks
    }

    public func stop() async {
        watchTask?.cancel()
        watchTask = nil
        microphone?.stop()
        microphone = nil
        if #available(macOS 14.4, *) {
            (tap as? CallSoundTap)?.stop()
        }
        tap = nil
        let tracks = [you, others].compactMap { $0 }
        you = nil
        others = nil
        // Closing waits for the last sound to be written, off the main thread.
        await Task.detached {
            for track in tracks { track.close() }
        }.value
        activeID = nil
        sources = []
        problem = nil
    }

    public func sound(of meetingID: UUID) -> MeetingSound? {
        // The files of the meeting being recorded aren't finished.
        guard meetingID != activeID else { return nil }
        let folder = folder(of: meetingID)
        func side(_ name: String) -> (url: URL, seconds: TimeInterval)? {
            let url = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path),
                  let seconds = try? MeetingAudioFile.repair(url)
            else { return nil }
            return (url, seconds)
        }
        let you = side(Self.youFile)
        let others = side(Self.othersFile)
        guard you != nil || others != nil else { return nil }
        return MeetingSound(
            you: you?.url, others: others?.url, duration: max(you?.seconds ?? 0, others?.seconds ?? 0)
        )
    }

    public func deleteSound(of meetingID: UUID) {
        guard meetingID != activeID else { return }
        try? FileManager.default.removeItem(at: folder(of: meetingID))
    }

    private static let youFile = "you.wav"
    private static let othersFile = "others.wav"

    private static func describe(_ error: any Error) -> String {
        if let error = error as? DictationError { return error.message }
        return error.localizedDescription
    }
}

enum MeetingRecorderError: LocalizedError {
    case alreadyRecording
    case needsNewerMacOS
    case nothingRecorded(String)

    var errorDescription: String? {
        switch self {
        case .alreadyRecording: "A meeting is being recorded already."
        case .needsNewerMacOS: "Recording a call's sound needs macOS 14.4 or later."
        case .nothingRecorded(let reason): reason
        }
    }
}
#endif
