//
//  DeviceSymbol.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import CoreAudio
import Foundation
import UniformTypeIdentifiers

enum DeviceSymbol {
    private static let typeSymbols: [(identifier: String, symbol: String)] = [
        ("com.apple.mac.notched-laptop", "macbook.gen2"),
        ("com.apple.mac.notchless-laptop", "macbook.gen1"),
        ("com.apple.mac.laptop", "macbook"),
        ("com.apple.imac", "desktopcomputer"),
        ("com.apple.macmini-2024", "macmini.gen3"),
        ("com.apple.macmini", "macmini.gen2"),
        ("com.apple.macstudio", "macstudio"),
        ("com.apple.macpro", "macpro.gen3"),
        ("com.apple.airpods-gen5", "airpods.gen4"),
        ("com.apple.airpods-gen4", "airpods.gen4"),
        ("com.apple.airpods-gen3", "airpods.gen3"),
        ("com.apple.airpods", "airpods"),
        ("com.apple.airpods-pro-2025", "airpods.pro.gen3"),
        ("com.apple.airpods-pro", "airpods.pro.gen1"),
        ("com.apple.airpods-max", "airpodsmax"),
        ("com.apple.beats-fit-pro", "beats.fit.pro"),
        ("com.apple.beats-flex", "beats.earphones"),
        ("com.apple.beats-x", "beats.earphones"),
        ("com.apple.beats-pill", "beats.pill.fill"),
        ("com.apple.beats-solo-buds", "beats.solobuds"),
        ("com.apple.beats-studio-buds", "beats.studiobuds"),
        ("com.apple.power-beats-3", "beats.powerbeats3"),
        ("com.apple.power-beats-4", "beats.powerbeats"),
        ("com.apple.power-beats-pro", "beats.powerbeatspro"),
        ("com.apple.beats-studio-pro", "beats.headphones"),
        ("com.apple.beats-360", "beats.headphones"),
        ("com.apple.beats-headphones", "beats.headphones"),
        ("com.apple.homepod-mini", "homepodmini"),
        ("com.apple.homepod", "homepod"),
        ("com.apple.iphone", "iphone"),
        ("com.apple.ipad", "ipad"),
        ("public.display", "display"),
        ("public.headphones", "headphones")
    ]

    static func symbol(for type: UTType?) -> String? {
        guard let type else { return nil }
        var identifiers = Set(type.supertypes.map(\.identifier))
        identifiers.insert(type.identifier)
        return typeSymbols.first { identifiers.contains($0.identifier) }?.symbol
    }

    static let genericOutput = "hifispeaker.fill"

    static let thisMac: String = {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [UInt8](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        let model = String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        let type = UTType(tag: model, tagClass: UTTagClass(rawValue: "com.apple.device-model-code"), conformingTo: nil)
        if let symbol = symbol(for: type) { return symbol }
        return model.hasPrefix("MacBook") ? "macbook" : "desktopcomputer"
    }()

    static func bluetoothIDs(modelUID: String) -> (vendor: UInt16, product: UInt16)? {
        let parts = modelUID.split(separator: " ").compactMap { UInt16($0, radix: 16) }
        guard parts.count == 2 else { return nil }
        let appleVendors: Set<UInt16> = [0x004C, 0x05AC]
        if appleVendors.contains(parts[1]) { return (parts[1], parts[0]) }
        if appleVendors.contains(parts[0]) { return (parts[0], parts[1]) }
        return (parts[1], parts[0])
    }

    private static func byName(_ name: String) -> String? {
        let lowered = name.lowercased()
        let table: [(String, String)] = [
            ("airpods max", "airpodsmax"), ("airpods pro", "airpods.pro"), ("airpods", "airpods"),
            ("powerbeats pro", "beats.powerbeatspro"), ("powerbeats", "beats.powerbeats"),
            ("beats studio buds", "beats.studiobuds"), ("beats solo buds", "beats.solobuds"),
            ("beats fit pro", "beats.fit.pro"), ("beats flex", "beats.earphones"), ("beats pill", "beats.pill.fill"),
            ("beats", "beats.headphones"), ("homepod mini", "homepodmini"), ("homepod", "homepod"),
            ("iphone", "iphone"), ("ipad", "ipad"), ("display", "display"), ("apple tv", "appletv")
        ]
        return table.first { lowered.contains($0.0) }?.1
    }

    static func name(transportType: UInt32, direction: AudioDirection, dataSource: UInt32?, modelUID: String, uid: String, deviceName: String) -> String {
        let fallback = direction == .output ? genericOutput : "mic.fill"
        switch transportType {
        case kAudioDeviceTransportTypeBuiltIn:
            if dataSource == 0x6864_706E || uid.localizedCaseInsensitiveContains("headphone") { return "headphones" }
            if direction == .input { return "mic.fill" }
            return thisMac
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            if modelUID.contains("BTHearingAid") { return "hearingdevice.ear" }
            if let ids = bluetoothIDs(modelUID: modelUID) {
                let tag = "\(ids.vendor):\(ids.product)"
                let type = UTType(tag: tag, tagClass: UTTagClass(rawValue: "public.bluetooth-vendor-product-id"), conformingTo: nil)
                if let symbol = symbol(for: type) { return symbol }
            }
            return byName(deviceName) ?? "headphones"
        case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt:
            return byName(deviceName) ?? fallback
        case kAudioDeviceTransportTypeDisplayPort:
            return "display"
        case kAudioDeviceTransportTypeHDMI:
            return "tv"
        case kAudioDeviceTransportTypeAirPlay:
            return byName(deviceName) ?? "airplayaudio"
        case kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless:
            return modelUID.lowercased().contains("ipad") ? "ipad" : "iphone"
        default:
            return fallback
        }
    }
}
