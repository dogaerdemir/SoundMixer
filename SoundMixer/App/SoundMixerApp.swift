//
//  SoundMixerApp.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import AppKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusItemController?

    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = StatusItemController()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.model.shutdown()
    }
}
