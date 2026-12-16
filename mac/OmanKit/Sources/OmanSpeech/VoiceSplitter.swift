@preconcurrency import FluidAudio
import Foundation
import OmanCore

/// Tells the voices in a meeting's call sound apart with FluidAudio's offline speaker split (pyannote's segmentation,
/// WeSpeaker's voice embeddings and VBx clustering), on the Mac. Its models, about 30 MB, are downloaded the first
/// time a meeting is written, and let go once the meeting is.
public actor VoiceSplitter: MeetingVoiceSplitting {
    private let directory: URL

    public init(directory: URL = SpeechService.defaultModelsDirectory.appendingPathComponent("speaker-split", isDirectory: true)) {
        self.directory = directory
    }

    public func voices(inFile url: URL) async throws -> [VoiceStretch] {
        let manager = OfflineDiarizerManager(config: .default)
        try await manager.prepareModels(directory: directory)
        let result = try await manager.process(url)
        return result.segments.map {
            VoiceStretch(voice: $0.speakerId, start: TimeInterval($0.startTimeSeconds), end: TimeInterval($0.endTimeSeconds))
        }
    }
}
