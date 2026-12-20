//
//  StatusItemController.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import AppKit
import SwiftUI
import ServiceManagement
#if SOUND_MIXER_SPARKLE
import Sparkle
#endif

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    let statusItem: NSStatusItem
    let model = MixerModel()
    private(set) lazy var panelController: MixerPanelController<MixerRootView> = MixerPanelController(rootView: MixerRootView(model: model) { [weak self] in
        self?.closePanel()
    })
    private(set) lazy var contextMenu = makeContextMenu()
    private var launchAtLoginItem: NSMenuItem?
    private var isShowingContextMenu = false
#if SOUND_MIXER_SPARKLE
    private let updates = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    private var automaticUpdatesItem: NSMenuItem?
    private var automaticInstallItem: NSMenuItem?
#endif

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        statusItem.autosaveName = "SoundMixerStatusItem"
        statusItem.behavior = []
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.setAccessibilityLabel("Sound Mixer")
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseUp])
        if #available(macOS 27.0, *) {
            statusItem.expandedInterfaceDelegate = self
        }
        panelController.onOpen = { [weak self] in self?.model.panelDidOpen() }
        panelController.onClose = { [weak self] in self?.panelDidClose() }
        updateIcon()
    }

    private func updateIcon() {
        let icon = withObservationTracking {
            model.statusIcon
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateIcon() }
        }
        statusItem.button?.image = Self.image(for: icon)
    }

    private static func image(for icon: (symbol: String, variableValue: Double?)) -> NSImage? {
        let image: NSImage?
        if let value = icon.variableValue {
            image = NSImage(systemSymbolName: icon.symbol, variableValue: max(value, 0.01), accessibilityDescription: nil)
        } else {
            image = NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil)
        }
        guard let image else { return nil }
        guard icon.symbol == "speaker.slash.fill",
              let reference = NSImage(systemSymbolName: "speaker.wave.3.fill", accessibilityDescription: nil) else {
            image.isTemplate = true
            return image
        }
        let size = NSSize(width: max(reference.size.width, image.size.width), height: max(reference.size.height, image.size.height))
        let padded = NSImage(size: size, flipped: false) { _ in
            image.draw(in: NSRect(x: 0, y: (size.height - image.size.height) / 2, width: image.size.width, height: image.size.height))
            return true
        }
        padded.isTemplate = true
        return padded
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if isSecondaryClick(NSApp.currentEvent) {
            showContextMenu()
        } else {
            togglePanel()
        }
    }

    private func isSecondaryClick(_ event: NSEvent?) -> Bool {
        if let event, event.type == .rightMouseDown || event.type == .rightMouseUp {
            return true
        }
        return isSecondaryInputHeld
    }

    private var isSecondaryInputHeld: Bool {
        NSEvent.pressedMouseButtons & 0b10 != 0 || NSEvent.modifierFlags.contains(.control)
    }

    private func closePanel() {
        panelController.close()
    }

    func togglePanel() {
        if panelController.isShown {
            panelController.close()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard let button = statusItem.button else { return }
        panelController.show(relativeTo: button)
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.panelController.isShown else { return }
                button.highlight(true)
            }
        }
    }

    private func panelDidClose() {
        model.panelDidClose()
        statusItem.button?.highlight(false)
        if #available(macOS 27.0, *) {
            statusItem.expandedInterfaceSession?.cancel()
        }
    }

    func showContextMenu() {
        panelController.close()
        isShowingContextMenu = true
        launchAtLoginItem?.state = LoginItem.isEnabled ? .on : .off
        statusItem.menu = contextMenu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
        isShowingContextMenu = false
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        let about = menu.addItem(withTitle: String(localized: "About Sound Mixer"), action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(.separator())
#if SOUND_MIXER_SPARKLE
        let check = menu.addItem(withTitle: String(localized: "Check for Updates…"), action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        check.target = updates
        automaticUpdatesItem = menu.addItem(withTitle: String(localized: "Check for Updates Automatically"), action: #selector(toggleUpdates), keyEquivalent: "")
        automaticUpdatesItem?.target = self
        automaticInstallItem = menu.addItem(withTitle: String(localized: "Install Updates Automatically"), action: #selector(toggleAutomaticInstall), keyEquivalent: "")
        automaticInstallItem?.target = self
        menu.addItem(.separator())
#endif
        let login = NSMenuItem(title: String(localized: "Launch at Login"), action: #selector(toggleLaunchAtLogin(_:)), keyEquivalent: "")
        login.target = self
        menu.addItem(login)
        launchAtLoginItem = login
        menu.addItem(.separator())
        let quit = NSMenuItem(title: String(localized: "Quit Sound Mixer"), action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        launchAtLoginItem?.state = LoginItem.isEnabled ? .on : .off
#if SOUND_MIXER_SPARKLE
        let checking = updates.updater.automaticallyChecksForUpdates
        automaticUpdatesItem?.state = checking ? .on : .off
        automaticInstallItem?.isHidden = !checking || !updates.updater.allowsAutomaticUpdates
        automaticInstallItem?.state = updates.updater.automaticallyDownloadsUpdates ? .on : .off
#endif
    }

#if SOUND_MIXER_SPARKLE
    @objc private func toggleUpdates() {
        updates.updater.automaticallyChecksForUpdates.toggle()
    }

    @objc private func toggleAutomaticInstall() {
        updates.updater.automaticallyDownloadsUpdates.toggle()
    }
#endif

    @objc private func showAbout() {
        NSApp.activate()
        var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
        if let license = Bundle.main.url(forResource: "LICENSE", withExtension: nil) {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            options[.credits] = NSAttributedString(string: "GNU GPL v3.0", attributes: [.link: license, .paragraphStyle: style])
        }
        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        do {
            try LoginItem.setEnabled(!LoginItem.isEnabled)
        } catch {
            NSSound.beep()
        }
        if LoginItem.needsApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc private func quit(_ sender: NSMenuItem) {
        NSApp.terminate(nil)
    }
}

@available(macOS 27.0, *)
extension StatusItemController: @MainActor NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) {
        guard !isShowingContextMenu else { return }
        if isSecondaryInputHeld {
            expandedInterfaceSession.cancel()
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated { self?.showContextMenu() }
            }
            return
        }
        showPanel()
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        guard !isShowingContextMenu else { return }
        panelController.close()
    }
}
