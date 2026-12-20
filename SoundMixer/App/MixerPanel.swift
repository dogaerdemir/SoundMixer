//
//  MixerPanel.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import AppKit
import SwiftUI

final class MixerPanel: NSPanel {
    var onCancel: (() -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 160), styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary, .canJoinAllApplications]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = false
        isExcludedFromWindowsMenu = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

final class PanelHostingView<Content: View>: NSHostingView<Content> {
    var onIntrinsicSizeInvalidated: (() -> Void)?

    required init(rootView: Content) {
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        onIntrinsicSizeInvalidated?()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

enum PanelMetrics {
    static let width: CGFloat = 308
    static let cornerRadius: CGFloat = 16
    static let gapBelowStatusItem: CGFloat = 0
    static let screenMargin: CGFloat = 8
}

@MainActor
final class MixerPanelController<Content: View>: NSObject, NSWindowDelegate {
    let panel = MixerPanel()
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?
    private(set) var isShown = false

    private let hosting: PanelHostingView<Content>
    private let glass = NSGlassEffectView()
    private var anchorRect: NSRect = .zero
    private var anchorScreen: NSScreen?
    private var monitors: [Any] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var resizeScheduled = false

    init(rootView: Content) {
        hosting = PanelHostingView(rootView: rootView)
        super.init()
        hosting.sizingOptions = [.intrinsicContentSize]
        glass.cornerRadius = PanelMetrics.cornerRadius
        glass.style = .regular
        glass.contentView = hosting
        let container = NSView(frame: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 160))
        container.wantsLayer = true
        container.layer?.cornerRadius = PanelMetrics.cornerRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        glass.frame = container.bounds
        glass.autoresizingMask = [.width, .height]
        container.addSubview(glass)
        panel.contentView = container
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        hosting.onIntrinsicSizeInvalidated = { [weak self] in self?.scheduleResize() }
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if isShown { close() } else { show(relativeTo: button) }
    }

    func show(relativeTo button: NSStatusBarButton) {
        guard let buttonWindow = button.window else { return }
        anchorRect = buttonWindow.frame
        anchorScreen = buttonWindow.screen ?? NSScreen.main
        onOpen?()
        hosting.layoutSubtreeIfNeeded()
        panel.setFrame(targetFrame(), display: true)
        isShown = true
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
        installDismissal()
    }

    func close() {
        guard isShown else { return }
        isShown = false
        removeDismissal()
        panel.orderOut(nil)
        onClose?()
    }

    private func targetFrame() -> NSRect {
        let ideal = hosting.intrinsicContentSize
        var top = anchorRect.minY - PanelMetrics.gapBelowStatusItem
        var x = anchorRect.minX
        var height = ideal.height
        if let visible = anchorScreen?.visibleFrame {
            top = min(top, visible.maxY)
            height = min(height, top - visible.minY - PanelMetrics.screenMargin)
            x = max(visible.minX + PanelMetrics.screenMargin, min(x, visible.maxX - PanelMetrics.width - PanelMetrics.screenMargin))
        }
        height = height.rounded(.up)
        return NSRect(x: x.rounded(), y: top - height, width: PanelMetrics.width, height: height)
    }

    private func scheduleResize() {
        guard isShown, !resizeScheduled else { return }
        resizeScheduled = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.resizeScheduled = false
                guard self.isShown else { return }
                let target = self.targetFrame()
                if target != self.panel.frame {
                    self.panel.setFrame(target, display: true)
                }
            }
        }
    }

    private func installDismissal() {
        let mouseDown: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) {
            monitors.append(monitor)
        }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification)
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        observers.append((center, token))
    }

    private func removeDismissal() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        observers.forEach { $0.0.removeObserver($0.1) }
        observers.removeAll()
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}
