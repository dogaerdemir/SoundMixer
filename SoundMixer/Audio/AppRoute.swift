//
//  AppRoute.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import CoreAudio
import Foundation
import Synchronization

final class GainBox: Sendable {
    private let bits: Atomic<UInt32>

    init(_ value: Float32) {
        bits = Atomic(value.bitPattern)
    }

    var value: Float32 {
        get { Float32(bitPattern: bits.load(ordering: .relaxed)) }
        set { bits.store(newValue.bitPattern, ordering: .relaxed) }
    }
}

struct AudioProcessReference: Hashable, Sendable {
    let objectID: AudioObjectID
    let pid: pid_t

    var isValid: Bool {
        guard HAL.value(objectID, HAL.address(kAudioObjectPropertyClass), default: AudioClassID(0)) == kAudioProcessClassID else { return false }
        return HAL.value(objectID, HAL.address(kAudioProcessPropertyPID), default: pid_t(-1)) == pid
    }
}

enum RouteError: Error {
    case noProcesses
    case permissionDenied
    case unsupportedFormat
    case failed(OSStatus)
}

private final class RenderState: @unchecked Sendable {
    let gain: GainBox
    let renderCount = Atomic<UInt64>(0)
    var current: Float32
    var coefficient: Float32 = 0.001
    var left = 0
    var right = 1
    var tapIsFirst = false

    init(gain: GainBox) {
        self.gain = gain
        current = gain.value
    }
}

final class AppRoute {
    static let aggregateUIDPrefix = "SoundMixer-"

    let deviceUID: String
    let deviceID: AudioObjectID
    var followsDefault: Bool
    private(set) var processes: Set<AudioProcessReference>
    private(set) var isStarted = false
    var idleSince: DispatchTime?
    var lastRenderCount: UInt64 = 0
    var stalledTicks = 0

    private let description: CATapDescription
    private let state: RenderState
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?

    var aggregate: AudioObjectID { aggregateID }
    var renderCount: UInt64 { state.renderCount.load(ordering: .relaxed) }

    init(name: String, processes: Set<AudioProcessReference>, deviceID: AudioObjectID, followsDefault: Bool, gain: GainBox) throws {
        let valid = processes.filter(\.isValid)
        guard !valid.isEmpty else { throw RouteError.noProcesses }
        guard let deviceUID = HAL.uid(deviceID) else { throw RouteError.failed(kAudioHardwareBadDeviceError) }
        self.processes = valid
        self.deviceID = deviceID
        self.deviceUID = deviceUID
        self.followsDefault = followsDefault
        state = RenderState(gain: gain)

        description = CATapDescription(stereoMixdownOfProcesses: valid.map(\.objectID))
        description.name = Self.aggregateUIDPrefix + name
        description.isPrivate = true
        description.isProcessRestoreEnabled = false
        description.muteBehavior = .unmuted

        do {
            try build()
        } catch {
            teardown()
            throw error
        }
    }

    private func build() throws {
        var status = AudioHardwareCreateProcessTap(description, &tapID)
        if status == kAudioDevicePermissionsError { throw RouteError.permissionDenied }
        guard status == noErr else { throw RouteError.failed(status) }

        description.muteBehavior = .muted
        status = writeDescription()
        if status == kAudioDevicePermissionsError { throw RouteError.permissionDenied }
        guard status == noErr else { throw RouteError.failed(status) }

        guard let format = HAL.value(tapID, HAL.address(kAudioTapPropertyFormat), default: AudioStreamBasicDescription()),
              format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0,
              format.mBitsPerChannel == 32,
              format.mChannelsPerFrame == 2 else { throw RouteError.unsupportedFormat }

        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: description.name,
            kAudioAggregateDeviceUIDKey: Self.aggregateUIDPrefix + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: deviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: deviceUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: !Self.isBluetooth(deviceID)
            ]]
        ]
        status = AudioHardwareCreateAggregateDevice(composition as CFDictionary, &aggregateID)
        guard status == noErr else { throw RouteError.failed(status) }

        let hardwareInputs = HAL.streams(deviceID, kAudioObjectPropertyScopeInput).map { HAL.streamFormat($0)?.mChannelsPerFrame ?? 0 }
        var aggregateInputs: [UInt32] = []
        for _ in 0..<40 {
            aggregateInputs = HAL.streams(aggregateID, kAudioObjectPropertyScopeInput).map { HAL.streamFormat($0)?.mChannelsPerFrame ?? 0 }
            if aggregateInputs.count == hardwareInputs.count + 1 { break }
            usleep(25_000)
        }
        guard aggregateInputs.count == hardwareInputs.count + 1 else { throw RouteError.unsupportedFormat }
        let tapIsLast = aggregateInputs.last == 2 && Array(aggregateInputs.dropLast()) == hardwareInputs
        let tapIsFirst = aggregateInputs.first == 2 && Array(aggregateInputs.dropFirst()) == hardwareInputs
        guard tapIsLast || tapIsFirst else { throw RouteError.unsupportedFormat }
        state.tapIsFirst = !tapIsLast

        let outputFormats = HAL.streams(aggregateID, kAudioObjectPropertyScopeOutput).compactMap(HAL.streamFormat)
        guard !outputFormats.isEmpty, outputFormats.allSatisfy({
            $0.mFormatID == kAudioFormatLinearPCM && $0.mFormatFlags & kAudioFormatFlagIsFloat != 0 && $0.mBitsPerChannel == 32
        }) else { throw RouteError.unsupportedFormat }
        let channelCount = outputFormats.reduce(0) { $0 + Int($1.mChannelsPerFrame) }
        guard channelCount > 0 else { throw RouteError.unsupportedFormat }
        let preferred = HAL.array(deviceID, HAL.address(kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyScopeOutput), of: UInt32.self)
        let left = preferred.count == 2 ? Int(preferred[0]) - 1 : 0
        let right = preferred.count == 2 ? Int(preferred[1]) - 1 : 1
        state.left = (0..<channelCount).contains(left) ? left : 0
        state.right = (0..<channelCount).contains(right) ? right : min(1, channelCount - 1)

        let sampleRate = HAL.value(aggregateID, HAL.address(kAudioDevicePropertyNominalSampleRate), default: Float64(48_000)) ?? 48_000
        state.coefficient = Float32(1 - exp(-1 / (0.03 * max(sampleRate, 8_000))))

        let state = state
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, nil) { @Sendable _, inputData, _, outputData, _ in
            AppRoute.render(state: state, inputData: inputData, outputData: outputData)
        }
        guard status == noErr, let procID else { throw RouteError.failed(status) }

        status = Self.enableOnlyInputStream(at: tapIsLast ? aggregateInputs.count - 1 : 0, count: aggregateInputs.count, aggregate: aggregateID, procID: procID)
        guard status == noErr else { throw RouteError.failed(status) }
    }

    private static func render(state: RenderState, inputData: UnsafePointer<AudioBufferList>, outputData: UnsafeMutablePointer<AudioBufferList>) {
        let output = UnsafeMutableAudioBufferListPointer(outputData)
        for buffer in output {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        state.renderCount.add(1, ordering: .relaxed)

        let input = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        guard input.count > 0 else { return }
        let tap = input[state.tapIsFirst ? 0 : input.count - 1]
        guard tap.mNumberChannels == 2, let source = tap.mData else { return }
        let samples = source.assumingMemoryBound(to: Float32.self)
        let sourceFrames = Int(tap.mDataByteSize) / (2 * MemoryLayout<Float32>.size)

        let target = state.gain.value
        let start = state.current
        let coefficient = state.coefficient
        var end = start
        var channelBase = 0
        for buffer in output {
            let channels = Int(buffer.mNumberChannels)
            defer { channelBase += channels }
            guard channels > 0, let data = buffer.mData else { continue }
            let left = state.left - channelBase
            let right = state.right - channelBase
            let hasLeft = left >= 0 && left < channels
            let hasRight = right >= 0 && right < channels
            guard hasLeft || hasRight else { continue }
            let destination = data.assumingMemoryBound(to: Float32.self)
            let frames = min(sourceFrames, Int(buffer.mDataByteSize) / (channels * MemoryLayout<Float32>.size))
            var gain = start
            for frame in 0..<frames {
                gain += (target - gain) * coefficient
                if hasLeft { destination[frame * channels + left] = samples[frame * 2] * gain }
                if hasRight { destination[frame * channels + right] = samples[frame * 2 + 1] * gain }
            }
            end = gain
        }
        state.current = abs(target - end) < 0.0001 ? target : end
    }

    private static func enableOnlyInputStream(at index: Int, count: Int, aggregate: AudioObjectID, procID: AudioDeviceIOProcID) -> OSStatus {
        guard count > 1 else { return noErr }
        guard (0..<count).contains(index),
              let header = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn),
              let streamCountOffset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mNumberStreams) else {
            return kAudioHardwareIllegalOperationError
        }
        let total = header + count * MemoryLayout<UInt32>.size
        let raw = UnsafeMutableRawPointer.allocate(byteCount: total, alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment)
        defer { raw.deallocate() }
        raw.storeBytes(of: unsafeBitCast(procID, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
        raw.storeBytes(of: UInt32(count), toByteOffset: streamCountOffset, as: UInt32.self)
        for stream in 0..<count {
            raw.storeBytes(of: UInt32(stream == index ? 1 : 0), toByteOffset: header + stream * MemoryLayout<UInt32>.size, as: UInt32.self)
        }
        var address = HAL.address(kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput)
        return AudioObjectSetPropertyData(aggregate, &address, 0, nil, UInt32(total), raw)
    }

    private static func isBluetooth(_ device: AudioObjectID) -> Bool {
        let transport = HAL.value(device, HAL.address(kAudioDevicePropertyTransportType), default: UInt32(0)) ?? 0
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    private func writeDescription() -> OSStatus {
        var address = HAL.address(kAudioTapPropertyDescription)
        var reference = description
        return withUnsafePointer(to: &reference) {
            AudioObjectSetPropertyData(tapID, &address, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), $0)
        }
    }

    func update(processes newProcesses: Set<AudioProcessReference>) -> Bool {
        let valid = newProcesses.filter(\.isValid)
        guard !valid.isEmpty else { return false }
        guard valid != processes else { return true }
        description.processes = valid.map(\.objectID)
        guard writeDescription() == noErr else { return false }
        processes = valid
        return true
    }

    func start() -> Bool {
        guard !isStarted, let procID else { return isStarted }
        state.current = state.gain.value
        guard AudioDeviceStart(aggregateID, procID) == noErr else { return false }
        isStarted = true
        idleSince = nil
        stalledTicks = 0
        lastRenderCount = renderCount
        return true
    }

    func stop() {
        guard isStarted, let procID else { return }
        AudioDeviceStop(aggregateID, procID)
        isStarted = false
    }

    func teardown() {
        if let procID {
            if isStarted { AudioDeviceStop(aggregateID, procID) }
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        isStarted = false
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    deinit {
        teardown()
    }
}
