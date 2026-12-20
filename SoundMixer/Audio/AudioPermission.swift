//
//  AudioPermission.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import AppKit

enum AudioPermission {
    enum Status: Int32 {
        case authorized = 0
        case denied = 1
        case unknown = 2
    }

    private typealias PreflightFunction = @convention(c) (CFString, CFDictionary?) -> Int32

    private static let preflightFunction: PreflightFunction? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW),
              let symbol = dlsym(handle, "TCCAccessPreflight") else { return nil }
        return unsafeBitCast(symbol, to: PreflightFunction.self)
    }()

    static var status: Status {
        guard let preflightFunction else { return .unknown }
        return Status(rawValue: preflightFunction("kTCCServiceAudioCapture" as CFString, nil)) ?? .unknown
    }

    static func openSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AudioCapture") else { return }
        NSWorkspace.shared.open(url)
    }
}
