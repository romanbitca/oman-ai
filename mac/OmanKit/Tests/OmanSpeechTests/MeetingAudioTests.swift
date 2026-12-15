import AVFoundation
import Foundation
import Testing
@testable import OmanCore
@testable import OmanSpeech

/// The sound files a meeting leaves until its transcript is saved: written as the sound comes, read by Parakeet, and
/// repaired after a crash.
@Suite struct MeetingAudioTests {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("oman-meeting-audio-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func aClosedFileReadsAsSixteenKilohertzMono() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("you.wav")
        let file = try MeetingAudioFile(creatingAt: url)
        file.append([Float](repeating: 0.25, count: 16_000))
        file.appendSilence(8_000)
        #expect(file.sampleCount == 24_000)
        file.close()

        let read = try AVAudioFile(forReading: url)
        #expect(read.fileFormat.sampleRate == 16_000)
        #expect(read.fileFormat.channelCount == 1)
        #expect(read.length == 24_000)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: read.processingFormat, frameCapacity: 24_000))
        try read.read(into: buffer)
        let samples = try #require(buffer.floatChannelData)[0]
        #expect(abs(samples[0] - 0.25) < 0.001)
        #expect(samples[20_000] == 0)
    }

    @Test func aFileLeftOpenByACrashIsRepaired() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("others.wav")
        let file = try MeetingAudioFile(creatingAt: url)
        file.append([Float](repeating: 0.1, count: 32_000))
        // Half a sample, as a crash can leave.
        let extra = try FileHandle(forWritingTo: url)
        try extra.seekToEnd()
        try extra.write(contentsOf: Data([1]))
        try extra.close()

        #expect(try MeetingAudioFile.repair(url) == 2)
        #expect(try AVAudioFile(forReading: url).length == 32_000)
        file.close()
    }

    @Test func eachSideKeepsTheRecordingsTimesWithSilence() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try MeetingAudioFile(creatingAt: folder.appendingPathComponent("you.wav"))
        let track = MeetingTrack(file: file, startTime: 100, keepsLive: true)
        let second = [Float](repeating: 0.5, count: 16_000)
        // A second late: a second of silence first.
        track.add(second, heardAt: 101)
        // A tenth of a second late is the jitter of buffers: nothing is added.
        track.add(second, heardAt: 102.1)
        // Three seconds late is a pause: it is filled.
        track.add(second, heardAt: 106.1)
        track.close()
        #expect(file.sampleCount == 113_600)

        // Live text reads up to the quietest moment near the end, then the rest at the end of the call.
        let first = try #require(track.takeLive(final: false))
        #expect(first.start == 0)
        #expect(first.samples.count == 81_600)
        let last = try #require(track.takeLive(final: true))
        #expect(abs(last.start - 5.1) < 0.000_1)
        #expect(last.samples.count == 32_000)
        #expect(track.takeLive(final: true) == nil)
    }

    @Test func liveTextWaitsForFourSeconds() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try MeetingAudioFile(creatingAt: folder.appendingPathComponent("you.wav"))
        let track = MeetingTrack(file: file, startTime: 0, keepsLive: true)
        track.add([Float](repeating: 0.5, count: 32_000), heardAt: 0)
        track.close()
        #expect(track.takeLive(final: false) == nil)
        #expect(track.takeLive(final: true)?.samples.count == 32_000)
    }

    @MainActor
    @Test func aStoppedRecordingsSoundIsFoundRepairedAndDeleted() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = MeetingRecorder(directory: folder)
        let id = UUID()
        let meetingFolder = folder.appendingPathComponent(id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: meetingFolder, withIntermediateDirectories: true)
        let file = try MeetingAudioFile(creatingAt: meetingFolder.appendingPathComponent("you.wav"))
        file.append([Float](repeating: 0.1, count: 24_000))

        let sound = try #require(recorder.sound(of: id))
        #expect(sound.you?.lastPathComponent == "you.wav")
        #expect(sound.others == nil)
        #expect(sound.duration == 1.5)
        #expect(recorder.sound(of: UUID()) == nil)

        file.close()
        recorder.deleteSound(of: id)
        #expect(!FileManager.default.fileExists(atPath: meetingFolder.path))
        #expect(recorder.sound(of: id) == nil)
    }
}
