//
//  BluetoothHeadphones.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 18.12.2026.
//

import CoreAudio
import Foundation
import IOBluetooth

enum ListeningMode: Int, Identifiable, CaseIterable {
    case off = 1
    case noiseCancellation = 2
    case transparency = 3
    case adaptive = 4

    static let displayOrder: [ListeningMode] = [.off, .transparency, .adaptive, .noiseCancellation]

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off: return String(localized: "Off")
        case .noiseCancellation: return String(localized: "Noise Cancellation")
        case .transparency: return String(localized: "Transparency")
        case .adaptive: return String(localized: "Adaptive")
        }
    }

    var symbolName: String {
        switch self {
        case .off: return "person.crop.circle"
        case .noiseCancellation: return "person.crop.circle.fill"
        case .transparency: return "person.crop.circle.dashed"
        case .adaptive: return "sparkles"
        }
    }
}

struct BatteryLevel: Hashable, Identifiable {
    let symbolName: String
    let percent: Int

    var id: String { symbolName }
}

enum SpatialAudioMode: CaseIterable {
    case off
    case fixed
    case headTracked

    var title: String {
        switch self {
        case .off: return String(localized: "Off")
        case .fixed: return String(localized: "Fixed")
        case .headTracked: return String(localized: "Head Tracked")
        }
    }
}

struct SpatialAudioState: Equatable {
    let processID: pid_t
    let selector: AudioObjectPropertySelector
    let mode: SpatialAudioMode
    let allowsHeadTracking: Bool
}

struct HeadphoneState: Equatable {
    var modes: [ListeningMode]
    var currentMode: ListeningMode?
    var battery: [BatteryLevel]
    let supportsConversationAwareness: Bool
    let supportsSpatialAudio: Bool
    let spatialAudio: SpatialAudioState?
}

@MainActor
enum BluetoothHeadphones {
    private static let adaptiveProductIDs: Set<Int> = [0x2014, 0x2024, 0x201B, 0x2027]
    private static let listeningModeSelector: AudioObjectPropertySelector = 0x6C73_746D
    private static let supportedModesSelector: AudioObjectPropertySelector = 0x6C73_6D73
    private static let productIDSelector: AudioObjectPropertySelector = 0x6261_6964
    private static let featuresSelector: AudioObjectPropertySelector = 0x6274_7366
    private static let spatialSupportSelector: AudioObjectPropertySelector = 0x7370_6170
    private static let spatialProcessSelector: AudioObjectPropertySelector = 0x6163_7363
    private static let multichannelAvailableSelector: AudioObjectPropertySelector = 0x7370_6176
    private static let multichannelStateSelector: AudioObjectPropertySelector = 0x7370_6373
    private static let stereoAvailableSelector: AudioObjectPropertySelector = 0x7370_7376
    private static let stereoStateSelector: AudioObjectPropertySelector = 0x7370_7373
    private static let trackingVisibleSelector: AudioObjectPropertySelector = 0x6874_6163
    private static let trackingAvailableSelector: AudioObjectPropertySelector = 0x6874_6176
    private static let trackingEnabledSelector: AudioObjectPropertySelector = 0x6874_7374

    static func isBluetooth(_ device: AudioDevice) -> Bool {
        device.transportType == kAudioDeviceTransportTypeBluetooth || device.transportType == kAudioDeviceTransportTypeBluetoothLE
    }

    static func state(for device: AudioDevice) -> HeadphoneState? {
        guard isBluetooth(device) else { return nil }
        var modes: [ListeningMode] = []
        var current: ListeningMode?
        if let mode = listeningMode(for: device),
           let supported = HAL.unlistedValue(device.id, supportedModesSelector), supported != 0 {
            current = mode
            let productID = Int(HAL.unlistedValue(device.id, productIDSelector) ?? 0)
            let hasAdaptive = current == .adaptive || adaptiveProductIDs.contains(productID)
            modes = ListeningMode.displayOrder.filter { $0 != .adaptive || hasAdaptive }
        }
        let battery = bluetoothDevice(for: device).map { battery($0, symbolName: device.symbolName) } ?? []
        let conversation = supportsConversationAwareness(device.id)
        let spatial = HAL.unlistedValue(device.id, spatialSupportSelector) == 1
        guard !modes.isEmpty || !battery.isEmpty || conversation || spatial else { return nil }
        return HeadphoneState(modes: modes, currentMode: current, battery: battery,
                              supportsConversationAwareness: conversation, supportsSpatialAudio: spatial,
                              spatialAudio: spatial ? spatialAudio(device.id) : nil)
    }

    static func listeningMode(for device: AudioDevice) -> ListeningMode? {
        guard isBluetooth(device), let raw = HAL.unlistedValue(device.id, listeningModeSelector) else { return nil }
        return ListeningMode(rawValue: Int(raw))
    }

    static func setMode(_ mode: ListeningMode, for device: AudioDevice) -> Bool {
        guard isBluetooth(device), HAL.defaultDevice(.output) == device.id, HAL.uid(device.id) == device.uid,
              HAL.isSettable(device.id, HAL.address(listeningModeSelector)) else { return false }
        return HAL.set(device.id, HAL.address(listeningModeSelector), UInt32(mode.rawValue)) == noErr
    }

    private static func supportsConversationAwareness(_ id: AudioObjectID) -> Bool {
        var address = HAL.address(featuresSelector)
        var reference: Unmanaged<CFDictionary>?
        var size = UInt32(MemoryLayout.size(ofValue: reference))
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr,
              size == MemoryLayout.size(ofValue: reference),
              AudioObjectGetPropertyData(id, &address, 0, nil, &size, &reference) == noErr,
              size == MemoryLayout.size(ofValue: reference),
              let features = reference?.takeRetainedValue() as? [String: Any] else { return false }
        return (features["kBluetoothAudioDeviceFeatureConversationDetect"] as? NSNumber)?.boolValue == true
    }

    static func spatialAudio(_ id: AudioObjectID) -> SpatialAudioState? {
        guard let pid = HAL.unlistedValue(id, spatialProcessSelector), pid > 0, pid <= Int32.max else { return nil }
        let selector: AudioObjectPropertySelector
        if HAL.unlistedValue(id, stereoAvailableSelector) == 1 {
            selector = stereoStateSelector
        } else if HAL.unlistedValue(id, multichannelAvailableSelector) == 1 {
            selector = multichannelStateSelector
        } else {
            return nil
        }
        guard HAL.isSettable(id, HAL.address(selector)), let enabled = HAL.unlistedValue(id, selector),
              enabled <= 1 else { return nil }
        let tracking = HAL.unlistedValue(id, trackingVisibleSelector) == 1 &&
            HAL.unlistedValue(id, trackingAvailableSelector) == 1
        let tracked = tracking && HAL.unlistedValue(id, trackingEnabledSelector) == 1
        return SpatialAudioState(processID: pid_t(pid), selector: selector,
                                 mode: enabled == 0 ? .off : tracked ? .headTracked : .fixed,
                                 allowsHeadTracking: tracking)
    }

    static func setSpatialAudio(_ mode: SpatialAudioMode, session: SpatialAudioState, for device: AudioDevice) -> Bool {
        guard isBluetooth(device), HAL.defaultDevice(.output) == device.id, HAL.uid(device.id) == device.uid,
              let current = spatialAudio(device.id), current.processID == session.processID,
              current.selector == session.selector, mode != .headTracked || current.allowsHeadTracking else { return false }
        var address = HAL.address(current.selector)
        var qualifier: UInt32 = 0
        var request = (pid: current.processID, headTracking: UInt8(mode == .headTracked ? 1 : 0),
                       enabled: UInt8(mode == .off ? 0 : 1), reserved: UInt16(0))
        let size = UInt32(MemoryLayout.size(ofValue: request))
        return AudioObjectSetPropertyData(device.id, &address, UInt32(MemoryLayout<UInt32>.size), &qualifier, size, &request) == noErr
    }

    private static func bluetoothDevice(for device: AudioDevice) -> IOBluetoothDevice? {
        guard isBluetooth(device) else { return nil }
        let address = String(device.uid.prefix(17))
        let octets = address.split(separator: "-")
        guard octets.count == 6, octets.allSatisfy({ $0.count == 2 && UInt8($0, radix: 16) != nil }),
              let bluetooth = IOBluetoothDevice(addressString: address), bluetooth.isConnected() else { return nil }
        return bluetooth
    }

    private static func battery(_ bluetooth: IOBluetoothDevice, symbolName: String) -> [BatteryLevel] {
        let left = integer(bluetooth, "batteryPercentLeft")
        let right = integer(bluetooth, "batteryPercentRight")
        let chargingCase = integer(bluetooth, "batteryPercentCase")
        let single = integer(bluetooth, "batteryPercentSingle")
        let isPro = symbolName.contains("pro")
        var levels: [BatteryLevel] = []
        if valid(left), valid(right), left != right {
            levels.append(BatteryLevel(symbolName: isPro ? "airpodpro.left" : "airpod.left", percent: left))
            levels.append(BatteryLevel(symbolName: isPro ? "airpodpro.right" : "airpod.right", percent: right))
        } else if valid(left) || valid(right) {
            levels.append(BatteryLevel(symbolName: symbolName, percent: valid(left) ? left : right))
        } else if valid(single) {
            levels.append(BatteryLevel(symbolName: symbolName, percent: single))
        }
        if valid(chargingCase) {
            levels.append(BatteryLevel(symbolName: "airpods.chargingcase.fill", percent: chargingCase))
        }
        return levels
    }

    private static func valid(_ percent: Int) -> Bool {
        (1...100).contains(percent)
    }

    private static func integer(_ bluetooth: IOBluetoothDevice, _ key: String) -> Int {
        guard bluetooth.responds(to: NSSelectorFromString(key)) else { return 0 }
        return (bluetooth.value(forKey: key) as? NSNumber)?.intValue ?? 0
    }

}

actor ConversationAwareness {
    private typealias CopyContext = @convention(c) (CFAllocator?, CFDictionary?, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> OSStatus
    private typealias Creator = @convention(block) () -> UnsafeMutableRawPointer?
    private typealias Initialize = @convention(c) (UnsafeMutableRawPointer, Selector, @escaping Creator) -> Unmanaged<NSObject>?
    private typealias SetEnabled = @convention(c) (NSObject, Selector, Bool, AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool

    private static let copyContext: CopyContext? = {
        guard dlopen("/System/Library/Frameworks/AVRouting.framework/AVRouting", RTLD_LAZY) != nil,
              let framework = dlopen("/System/Library/PrivateFrameworks/MediaExperience.framework/MediaExperience", RTLD_LAZY),
              let function = dlsym(framework, "FigRoutingContextRemoteCopySystemAudioContext") else { return nil }
        return unsafeBitCast(function, to: CopyContext.self)
    }()

    private static func makeContext() -> NSObject? {
        let selector = NSSelectorFromString("initWithFigRoutingContextCreator:")
        guard let copyContext,
              let type = NSClassFromString("AVFigRoutingContextOutputContextImpl") as? NSObject.Type,
              let method = class_getInstanceMethod(type, selector),
              let signature = method_getTypeEncoding(method), String(cString: signature) == "@24@0:8@?16",
              let instance = type.perform(NSSelectorFromString("alloc"))?.toOpaque() else { return nil }
        let initialize = unsafeBitCast(method_getImplementation(method), to: Initialize.self)
        return initialize(instance, selector) {
            var context: UnsafeMutableRawPointer?
            return copyContext(nil, nil, &context) == noErr ? context : nil
        }?.takeRetainedValue()
    }

    private func output(in context: NSObject, for device: AudioDevice) -> NSObject? {
        guard HAL.defaultDevice(.output) == device.id, HAL.uid(device.id) == device.uid,
              context.responds(to: NSSelectorFromString("associatedAudioDeviceID")),
              context.value(forKey: "associatedAudioDeviceID") as? String == device.uid,
              context.responds(to: NSSelectorFromString("outputDevices")),
              let devices = context.value(forKey: "outputDevices") as? [NSObject] else { return nil }
        let address = String(device.uid.prefix(17))
        return devices.first { output in
            output.responds(to: NSSelectorFromString("deviceID")) &&
            output.value(forKey: "deviceID") as? String == address &&
            output.responds(to: NSSelectorFromString("supportsConversationDetection")) &&
            output.value(forKey: "supportsConversationDetection") as? Bool == true
        }
    }

    func isEnabled(for device: AudioDevice) -> Bool? {
        guard let context = Self.makeContext(), let output = output(in: context, for: device),
              output.responds(to: NSSelectorFromString("isConversationDetectionEnabled")) else { return nil }
        return withExtendedLifetime(context) {
            output.value(forKey: "isConversationDetectionEnabled") as? Bool
        }
    }

    func set(_ enabled: Bool, for device: AudioDevice) -> Bool {
        let selector = NSSelectorFromString("setConversationDetectionEnabled:error:")
        guard !Task.isCancelled, let context = Self.makeContext(), let output = output(in: context, for: device),
              let method = class_getInstanceMethod(type(of: output), selector),
              let signature = method_getTypeEncoding(method), String(cString: signature) == "B28@0:8B16^@20",
              HAL.defaultDevice(.output) == device.id else { return false }
        let setEnabled = unsafeBitCast(method_getImplementation(method), to: SetEnabled.self)
        return withExtendedLifetime(context) {
            var error: NSError?
            return setEnabled(output, selector, enabled, &error) && error == nil
        }
    }
}
