//
//  HAL.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import AudioToolbox
import CoreAudio
import Foundation

enum AudioDirection: Sendable {
    case output
    case input

    var scope: AudioObjectPropertyScope {
        self == .output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput
    }
}

struct AudioDevice: Identifiable, Hashable, Sendable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let transportType: UInt32
    let modelUID: String
    let dataSource: UInt32?
    let symbolName: String
}

struct VolumeState: Equatable, Sendable {
    var volume: Float
    var isMuted: Bool
    var canSetVolume: Bool
    var canMute: Bool
}

enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func has(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        return AudioObjectHasProperty(object, &address)
    }

    static func isSettable(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(object, &address) else { return false }
        return AudioObjectIsPropertySettable(object, &address, &settable) == noErr && settable.boolValue
    }

    static func value<T>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, default initial: T) -> T? {
        var address = address
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }

    static func array<T>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, of type: T.Type) -> [T] {
        var address = address
        var size: UInt32 = 0
        guard AudioObjectHasProperty(object, &address),
              AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let stride = MemoryLayout<T>.stride
        guard Int(size).isMultiple(of: stride) else { return [] }
        let capacity = Int(size) / stride
        let buffer = UnsafeMutablePointer<T>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, buffer) == noErr,
              Int(size).isMultiple(of: stride), Int(size) / stride <= capacity else { return [] }
        return Array(UnsafeBufferPointer(start: buffer, count: Int(size) / stride))
    }

    static func string(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> String? {
        var address = address
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var reference: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &reference) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        guard status == noErr, let reference else { return nil }
        return reference.takeRetainedValue() as String
    }

    @discardableResult
    static func set<T>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ newValue: T) -> OSStatus {
        var address = address
        var newValue = newValue
        return withUnsafePointer(to: &newValue) {
            AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<T>.size), $0)
        }
    }

    static func dataSourceName(_ device: AudioObjectID, _ scope: AudioObjectPropertyScope, _ source: UInt32) -> String? {
        var address = address(kAudioDevicePropertyDataSourceNameForIDCFString, scope)
        var source = source
        var reference: Unmanaged<CFString>?
        return withUnsafeMutablePointer(to: &source) { sourcePointer in
            withUnsafeMutablePointer(to: &reference) { referencePointer in
                var translation = AudioValueTranslation(
                    mInputData: UnsafeMutableRawPointer(sourcePointer),
                    mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
                    mOutputData: UnsafeMutableRawPointer(referencePointer),
                    mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size))
                var size = UInt32(MemoryLayout<AudioValueTranslation>.size)
                guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &translation) == noErr,
                      let value = referencePointer.pointee else { return nil }
                return value.takeRetainedValue() as String
            }
        }
    }

    static func unlistedValue(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr,
              size == MemoryLayout<UInt32>.size else { return nil }
        return value
    }

    static func uid(_ device: AudioObjectID) -> String? {
        string(device, address(kAudioDevicePropertyDeviceUID))
    }

    static func streams(_ device: AudioObjectID, _ scope: AudioObjectPropertyScope) -> [AudioObjectID] {
        array(device, address(kAudioDevicePropertyStreams, scope), of: AudioObjectID.self)
    }

    static func streamFormat(_ stream: AudioObjectID) -> AudioStreamBasicDescription? {
        value(stream, address(kAudioStreamPropertyVirtualFormat), default: AudioStreamBasicDescription())
    }

    static func deviceIDs() -> [AudioObjectID] {
        array(system, address(kAudioHardwarePropertyDevices), of: AudioObjectID.self)
    }

    static func defaultDevice(_ direction: AudioDirection) -> AudioObjectID? {
        let selector = direction == .output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice
        guard let id = value(system, address(selector), default: AudioObjectID(kAudioObjectUnknown)),
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    static func defaultSystemOutputDevice() -> AudioObjectID? {
        guard let id = value(system, address(kAudioHardwarePropertyDefaultSystemOutputDevice), default: AudioObjectID(kAudioObjectUnknown)),
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    static func canBeDefault(_ device: AudioObjectID, _ direction: AudioDirection) -> Bool {
        (value(device, address(kAudioDevicePropertyDeviceCanBeDefaultDevice, direction.scope), default: UInt32(0)) ?? 0) != 0
    }

    static func isPrivateAggregate(_ device: AudioObjectID) -> Bool {
        var address = address(kAudioAggregateDevicePropertyComposition)
        guard AudioObjectHasProperty(device, &address) else { return false }
        var reference: Unmanaged<CFDictionary>?
        var size = UInt32(MemoryLayout<Unmanaged<CFDictionary>?>.size)
        let status = withUnsafeMutablePointer(to: &reference) {
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0)
        }
        guard status == noErr, let reference else { return false }
        let composition = reference.takeRetainedValue() as NSDictionary
        return (composition[kAudioAggregateDeviceIsPrivateKey] as? NSNumber)?.boolValue ?? false
    }

    static func displayName(_ device: AudioObjectID, _ direction: AudioDirection) -> String {
        if let source = value(device, address(kAudioDevicePropertyDataSource, direction.scope), default: UInt32(0)),
           let name = dataSourceName(device, direction.scope, source), !name.isEmpty {
            return name
        }
        return string(device, address(kAudioObjectPropertyName)) ?? ""
    }

    static func sortRank(_ transportType: UInt32) -> Int {
        switch transportType {
        case kAudioDeviceTransportTypeBuiltIn: return 0
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return 4
        case kAudioDeviceTransportTypeAirPlay: return 5
        default: return 1
        }
    }

    static func devices(_ direction: AudioDirection, excludingUIDs excluded: Set<String> = []) -> [AudioDevice] {
        unsortedDevices(direction, excludingUIDs: excluded).sorted {
            let left = sortRank($0.transportType)
            let right = sortRank($1.transportType)
            if left != right { return left < right }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private static func unsortedDevices(_ direction: AudioDirection, excludingUIDs excluded: Set<String>) -> [AudioDevice] {
        deviceIDs().compactMap { id in
            guard canBeDefault(id, direction) else { return nil }
            guard (value(id, address(kAudioDevicePropertyIsHidden), default: UInt32(0)) ?? 0) == 0 else { return nil }
            guard (value(id, address(kAudioDevicePropertyDeviceIsAlive), default: UInt32(1)) ?? 1) != 0 else { return nil }
            guard let uid = string(id, address(kAudioDevicePropertyDeviceUID)), !excluded.contains(uid) else { return nil }
            guard !isPrivateAggregate(id) else { return nil }
            let transport = value(id, address(kAudioDevicePropertyTransportType), default: UInt32(0)) ?? 0
            let modelUID = string(id, address(kAudioDevicePropertyModelUID)) ?? ""
            let source = value(id, address(kAudioDevicePropertyDataSource, direction.scope), default: UInt32(0))
            let name = displayName(id, direction)
            let symbol = DeviceSymbol.name(transportType: transport, direction: direction, dataSource: source, modelUID: modelUID, uid: uid, deviceName: name)
            return AudioDevice(id: id, uid: uid, name: name, transportType: transport, modelUID: modelUID, dataSource: source, symbolName: symbol)
        }
    }

    static func setDefaultDevice(_ device: AudioObjectID, _ direction: AudioDirection) -> Bool {
        guard canBeDefault(device, direction) else { return false }
        switch direction {
        case .input:
            return set(system, address(kAudioHardwarePropertyDefaultInputDevice), device) == noErr
        case .output:
            let previousOutput = defaultDevice(.output)
            let alertsFollowOutput = previousOutput != nil && previousOutput == defaultSystemOutputDevice()
            guard set(system, address(kAudioHardwarePropertyDefaultOutputDevice), device) == noErr else { return false }
            let canBeSystem = (value(device, address(kAudioDevicePropertyDeviceCanBeDefaultSystemDevice, kAudioObjectPropertyScopeOutput), default: UInt32(0)) ?? 0) != 0
            if alertsFollowOutput && canBeSystem {
                set(system, address(kAudioHardwarePropertyDefaultSystemOutputDevice), device)
            }
            return true
        }
    }
}

enum MasterVolume {
    static let muteEpsilon: Float = 0.001
    private static let virtualMainVolume = HAL.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)

    private static func stereoChannels(_ device: AudioObjectID) -> [UInt32] {
        let preferred = HAL.array(device, HAL.address(kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyScopeOutput), of: UInt32.self)
        return preferred.count == 2 ? preferred : [1, 2]
    }

    private static func volumeElements(_ device: AudioObjectID) -> [UInt32] {
        if HAL.isSettable(device, HAL.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain)) {
            return [kAudioObjectPropertyElementMain]
        }
        return stereoChannels(device).filter {
            HAL.isSettable(device, HAL.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, $0))
        }
    }

    private static func muteElements(_ device: AudioObjectID) -> [UInt32] {
        if HAL.has(device, HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain)) {
            return [kAudioObjectPropertyElementMain]
        }
        return stereoChannels(device).filter {
            HAL.has(device, HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, $0))
        }
    }

    static func canSetVolume(_ device: AudioObjectID) -> Bool {
        HAL.isSettable(device, virtualMainVolume) || !volumeElements(device).isEmpty
    }

    static func rawVolume(_ device: AudioObjectID) -> Float? {
        if let value = HAL.value(device, virtualMainVolume, default: Float32(0)) { return value }
        let values = volumeElements(device).compactMap {
            HAL.value(device, HAL.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, $0), default: Float32(0))
        }
        return values.isEmpty ? nil : values.reduce(0, +) / Float(values.count)
    }

    static func isMuted(_ device: AudioObjectID) -> Bool {
        muteElements(device).contains {
            (HAL.value(device, HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, $0), default: UInt32(0)) ?? 0) != 0
        }
    }

    static func state(_ device: AudioObjectID) -> VolumeState {
        let canSet = canSetVolume(device)
        let elements = muteElements(device)
        let muted = isMuted(device)
        let canMute = elements.contains {
            HAL.isSettable(device, HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, $0))
        }
        let volume: Float = muted ? 0 : (canSet ? (rawVolume(device) ?? 1) : 1)
        return VolumeState(volume: volume, isMuted: muted, canSetVolume: canSet, canMute: canMute)
    }

    @discardableResult
    static func setMuted(_ muted: Bool, device: AudioObjectID) -> Bool {
        var succeeded = false
        for element in muteElements(device) {
            let address = HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, element)
            if HAL.isSettable(device, address), HAL.set(device, address, UInt32(muted ? 1 : 0)) == noErr { succeeded = true }
        }
        return succeeded
    }

    @discardableResult
    static func setVolume(_ volume: Float, device: AudioObjectID) -> Bool {
        let clamped = min(max(volume, 0), 1)
        let shouldMute = clamped < muteEpsilon
        if isMuted(device) != shouldMute { setMuted(shouldMute, device: device) }
        if HAL.isSettable(device, virtualMainVolume) {
            return HAL.set(device, virtualMainVolume, Float32(clamped)) == noErr
        }
        var succeeded = false
        for element in volumeElements(device) {
            if HAL.set(device, HAL.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, element), Float32(clamped)) == noErr { succeeded = true }
        }
        return succeeded
    }
}
