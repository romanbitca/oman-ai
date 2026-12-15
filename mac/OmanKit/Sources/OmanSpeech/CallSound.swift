#if os(macOS)
import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation
import OmanCore

/// Core Audio's list of the processes that play or record sound, from macOS 14.2.
enum AudioProcesses {
    struct Process: Equatable {
        let object: AudioObjectID
        let pid: pid_t
        let bundleID: String
        /// Whether it is recording from an input, such as the microphone, now.
        let isUsingInput: Bool
    }

    @available(macOS 14.2, *)
    static func all() -> [Process] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = propertyAddress(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        return objects.compactMap { object in
            guard let pid: pid_t = value(kAudioProcessPropertyPID, of: object, empty: -1), pid != own,
                  let bundleID = string(kAudioProcessPropertyBundleID, of: object), !bundleID.isEmpty
            else { return nil }
            let input: UInt32 = value(kAudioProcessPropertyIsRunningInput, of: object, empty: 0) ?? 0
            return Process(object: object, pid: pid, bundleID: bundleID, isUsingInput: input != 0)
        }
    }

    /// The audio objects of the processes whose bundle identifiers begin with one of `prefixes`.
    @available(macOS 14.2, *)
    static func objects(from prefixes: [String]) -> [AudioObjectID] {
        guard !prefixes.isEmpty else { return [] }
        return all().filter { process in prefixes.contains { process.bundleID.hasPrefix($0) } }.map(\.object).sorted()
    }

    /// OmanAI's own audio object, to leave out of a tap on everything the Mac plays. Nil until it has made a sound.
    @available(macOS 14.2, *)
    static func ownObject() -> AudioObjectID? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = propertyAddress(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = ProcessInfo.processInfo.processIdentifier
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            system, &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object
        )
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }

    static func defaultOutputUID() -> String? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let device: AudioObjectID = value(kAudioHardwarePropertyDefaultSystemOutputDevice, of: system, empty: 0),
              device != kAudioObjectUnknown
        else { return nil }
        return string(kAudioDevicePropertyDeviceUID, of: device)
    }

    static func propertyAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
    }

    static func value<Value>(_ selector: AudioObjectPropertySelector, of object: AudioObjectID, empty: Value) -> Value? {
        var address = propertyAddress(selector)
        var size = UInt32(MemoryLayout<Value>.size)
        var result = empty
        let status = withUnsafeMutablePointer(to: &result) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        }
        return status == noErr ? result : nil
    }

    static func string(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> String? {
        var address = propertyAddress(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var result: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &result) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let result else { return nil }
        return result.takeRetainedValue() as String
    }
}

/// Turns the tap's sound into the meeting's format, on the tap's own queue.
private final class CallSoundReceiver: @unchecked Sendable {
    let format: AVAudioFormat
    let converter: AVAudioConverter
    let track: MeetingTrack

    init?(format: AVAudioFormat, track: MeetingTrack) {
        guard let converter = AVAudioConverter(from: format, to: SpeechAudio.format16k) else { return nil }
        self.format = format
        self.converter = converter
        self.track = track
    }

    func receive(_ input: UnsafePointer<AudioBufferList>, time: UnsafePointer<AudioTimeStamp>) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil),
              buffer.frameLength > 0,
              let converted = MicrophoneCapture.convert(buffer, with: converter, to: SpeechAudio.format16k)
        else { return }
        let stamp = time.pointee
        let heardAt = stamp.mFlags.contains(.hostTimeValid)
            ? AVAudioTime.seconds(forHostTime: stamp.mHostTime)
            : AVAudioTime.seconds(forHostTime: mach_absolute_time()) - Double(buffer.frameLength) / format.sampleRate
        track.setLevel(MicrophoneCapture.level(of: converted))
        track.add(SpeechAudio.samples(of: converted), heardAt: heardAt)
    }
}

/// The sound of other apps, through a Core Audio process tap: of the given processes, or of everything the Mac plays
/// but OmanAI when there are none. The tap doesn't mute them, so the person hears the call as before.
@available(macOS 14.4, *)
final class CallSoundTap {
    /// The processes whose sound is recorded; empty means everything the Mac plays.
    let processes: [AudioObjectID]
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var receiver: CallSoundReceiver?
    private let queue = DispatchQueue(label: "OmanAI.callSound", qos: .userInitiated)

    init(processes: [AudioObjectID]) {
        self.processes = processes
    }

    /// Starts recording into `track`. macOS asks the first time whether OmanAI may record other apps' sound.
    func start(into track: MeetingTrack) throws {
        let description = processes.isEmpty
            ? CATapDescription(stereoGlobalTapButExcludeProcesses: AudioProcesses.ownObject().map { [$0] } ?? [])
            : CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr else { throw CallSoundError.failed("the tap", status) }
        tapID = tap

        guard var stream = AudioProcesses.value(kAudioTapPropertyFormat, of: tap, empty: AudioStreamBasicDescription())
        else {
            stop()
            throw CallSoundError.failed("the tap's format", 0)
        }
        guard let format = AVAudioFormat(streamDescription: &stream),
              let receiver = CallSoundReceiver(format: format, track: track)
        else {
            stop()
            throw CallSoundError.failed("the tap's format", 0)
        }
        self.receiver = receiver

        guard let outputUID = AudioProcesses.defaultOutputUID() else {
            stop()
            throw CallSoundError.noOutput
        }
        // A private device that only OmanAI sees, made of the Mac's output for its clock and the tap.
        let device: [String: Any] = [
            kAudioAggregateDeviceNameKey: "OmanAI call sound",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString],
            ],
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(device as CFDictionary, &aggregate)
        guard status == noErr else {
            stop()
            throw CallSoundError.failed("the recording device", status)
        }
        aggregateID = aggregate

        var proc: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, queue) { _, input, inputTime, _, _ in
            receiver.receive(input, time: inputTime)
        }
        guard status == noErr, let proc else {
            stop()
            throw CallSoundError.failed("the recording", status)
        }
        procID = proc
        status = AudioDeviceStart(aggregate, proc)
        guard status == noErr else {
            stop()
            throw CallSoundError.failed("the recording", status)
        }
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        procID = nil
        aggregateID = kAudioObjectUnknown
        tapID = kAudioObjectUnknown
        // Lets the last buffer finish before the receiver goes.
        queue.sync {}
        receiver = nil
    }

    deinit {
        stop()
    }
}

enum CallSoundError: LocalizedError {
    case failed(String, OSStatus)
    case noOutput

    var errorDescription: String? {
        switch self {
        case .failed(let what, let status): "macOS couldn't start \(what) (error \(status))."
        case .noOutput: "The Mac has no sound output to record from."
        }
    }
}
#endif
