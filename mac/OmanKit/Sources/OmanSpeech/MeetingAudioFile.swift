import Foundation
import OmanCore

/// One side of a meeting as it is recorded: a WAV file of 16-bit samples, 16,000 a second, one channel, written as
/// the sound comes in. Its header says how long it is only once it is closed, so a file left by a crash is repaired
/// before it is read.
final class MeetingAudioFile: @unchecked Sendable {
    static let sampleRate = 16_000
    static let headerSize = 44

    let url: URL
    private let handle: FileHandle
    private let lock = NSLock()
    private var written = 0
    private var isClosed = false

    init(creatingAt url: URL) throws {
        self.url = url
        guard FileManager.default.createFile(atPath: url.path, contents: Self.header(dataBytes: 0)) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    /// How many samples are in the file.
    var sampleCount: Int { lock.withLock { written } }

    func append(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        let data = Self.pcm(samples)
        lock.withLock {
            guard !isClosed, (try? handle.write(contentsOf: data)) != nil else { return }
            written += samples.count
        }
    }

    func appendSilence(_ count: Int) {
        guard count > 0 else { return }
        append([Float](repeating: 0, count: count))
    }

    /// Writes the length into the header. Nothing more can be added.
    func close() {
        let wasOpen = lock.withLock {
            defer { isClosed = true }
            return !isClosed
        }
        guard wasOpen else { return }
        try? handle.close()
        _ = try? Self.repair(url)
    }

    /// Writes the lengths into the header from the file's size, as closing does, and returns the length in seconds.
    @discardableResult
    static func repair(_ url: URL) throws -> TimeInterval {
        let size = fileSize(url)
        guard size >= headerSize else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path]) }
        // A crash can leave half a sample at the end.
        let dataBytes = (size - headerSize) & ~1
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: 4)
        try handle.write(contentsOf: le32(UInt32(clamping: 36 + dataBytes)))
        try handle.seek(toOffset: 40)
        try handle.write(contentsOf: le32(UInt32(clamping: dataBytes)))
        return Double(dataBytes / 2) / Double(sampleRate)
    }

    /// The file's size in bytes, or 0 when it can't be read.
    static func fileSize(_ url: URL) -> Int {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.intValue ?? 0
    }

    static func header(dataBytes: Int) -> Data {
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(le32(UInt32(clamping: 36 + dataBytes)))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.append(le32(16))
        // Plain PCM, one channel.
        data.append(le16(1))
        data.append(le16(1))
        data.append(le32(UInt32(sampleRate)))
        // Bytes a second, and bytes a sample.
        data.append(le32(UInt32(sampleRate * 2)))
        data.append(le16(2))
        data.append(le16(16))
        data.append(contentsOf: Array("data".utf8))
        data.append(le32(UInt32(clamping: dataBytes)))
        return data
    }

    static func pcm(_ samples: [Float]) -> Data {
        var data = Data(count: samples.count * 2)
        data.withUnsafeMutableBytes { raw in
            for (index, sample) in samples.enumerated() {
                let clamped = sample.isFinite ? max(-1, min(1, sample)) : 0
                let value = Int16((clamped * 32_767).rounded())
                raw.storeBytes(of: value.littleEndian, toByteOffset: index * 2, as: Int16.self)
            }
        }
        return data
    }

    private static func le32(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }

    private static func le16(_ value: UInt16) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }
}

/// One side of a recording as it comes in: its file, how loud it is now, and for live text its newest sound. Sound
/// arrives with the time it was heard, so a side that starts late or stops for a while is filled with silence and
/// both sides keep the same times.
final class MeetingTrack: @unchecked Sendable {
    static let sampleRate = Double(MeetingAudioFile.sampleRate)
    /// A gap shorter than this is the jitter of buffers arriving, not a pause in the sound.
    static let gapToFill = Int(sampleRate / 2)
    /// Live text that isn't read for a minute drops its oldest sound, so memory stays small.
    static let liveLimit = Int(sampleRate * 60)

    let file: MeetingAudioFile
    private let startTime: TimeInterval
    private let keepsLive: Bool
    private let writeQueue = DispatchQueue(label: "OmanAI.meetingTrack", qos: .userInitiated)
    private let lock = NSLock()
    private var level: Float = 0
    private var hasStarted = false
    private var live: [Float] = []
    /// Where `live` starts in the file, in samples.
    private var liveStart = 0

    /// `startTime` is when the recording began, in the host clock's seconds.
    init(file: MeetingAudioFile, startTime: TimeInterval, keepsLive: Bool) {
        self.file = file
        self.startTime = startTime
        self.keepsLive = keepsLive
    }

    var currentLevel: Float { lock.withLock { level } }

    func setLevel(_ level: Float) {
        lock.withLock { self.level = level }
    }

    /// Sound at 16 kHz whose first sample was heard at `time`, in the host clock's seconds.
    func add(_ samples: [Float], heardAt time: TimeInterval) {
        writeQueue.async { [self] in
            let expected = Int(((time - startTime) * Self.sampleRate).rounded())
            let gap = expected - file.sampleCount
            // The first sound lines up with the recording's start; later, only a real gap is filled.
            if gap > 0, !hasStarted || gap >= Self.gapToFill {
                write([Float](repeating: 0, count: gap))
            }
            hasStarted = true
            write(samples)
        }
    }

    private func write(_ samples: [Float]) {
        let position = file.sampleCount
        file.append(samples)
        guard keepsLive else { return }
        lock.withLock {
            if live.isEmpty { liveStart = position }
            live.append(contentsOf: samples)
            if live.count > Self.liveLimit {
                let dropped = live.count - Self.liveLimit
                live.removeFirst(dropped)
                liveStart += dropped
            }
        }
    }

    /// The sound since the last time, up to its quietest moment near the end, or all of it when `final`. Nil when
    /// there are fewer than four seconds to read.
    func takeLive(final: Bool) -> MeetingAudioChunk? {
        lock.withLock {
            guard !live.isEmpty, final || live.count >= Int(Self.sampleRate * 4) else { return nil }
            let cut = final ? live.count : MeetingAudioCut.quietestPoint(in: live, sampleRate: Self.sampleRate)
            guard cut > 0 else { return nil }
            let chunk = MeetingAudioChunk(start: Double(liveStart) / Self.sampleRate, samples: Array(live[..<cut]))
            live.removeFirst(cut)
            liveStart += cut
            return chunk
        }
    }

    /// Waits for what is still being written, then closes the file.
    func close() {
        writeQueue.sync { file.close() }
    }
}
