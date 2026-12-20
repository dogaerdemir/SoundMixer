//
//  MixerModel.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import AppKit
import CoreAudio
import Observation

struct AppItem: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    var level: Double
}

@MainActor
@Observable
final class MixerModel {
    private(set) var volume: Double = 0
    private(set) var canSetVolume = false
    private(set) var outputs: [AudioDevice] = []
    private(set) var inputs: [AudioDevice] = []
    private(set) var selectedOutput: AudioObjectID?
    private(set) var selectedInput: AudioObjectID?
    private(set) var apps: [AppItem] = []
    private(set) var needsPermission = false
    private(set) var headphones: HeadphoneState?
    private(set) var listeningModeError = false
    private(set) var conversationEnabled: Bool?
    private(set) var changingConversation = false
    private(set) var conversationError: String?
    private(set) var changingSpatialAudio = false
    private(set) var spatialAudioError = false

    var statusIcon: (symbol: String, variableValue: Double?) {
        if volume < 0.001 { return ("speaker.slash.fill", nil) }
        if let device = outputs.first(where: { $0.id == selectedOutput }),
           device.symbolName != DeviceSymbol.thisMac, device.symbolName != DeviceSymbol.genericOutput {
            return (device.symbolName, nil)
        }
        return ("speaker.wave.3.fill", volume)
    }

    @ObservationIgnored private var engine: MixerEngine!
    @ObservationIgnored private let monitor = HardwareMonitor()
    @ObservationIgnored private let writeQueue = DispatchQueue(label: "com.dogaerdemir.SoundMixer.writes", qos: .userInitiated)
    @ObservationIgnored private var pendingVolume: Float?
    @ObservationIgnored private var isWritingVolume = false
    @ObservationIgnored private var isDraggingVolume = false
    @ObservationIgnored private var entries: [AudioProcessEntry] = []
    @ObservationIgnored private var resolved: [AudioProcessReference: (app: ResolvedAudioApp, seen: Date)] = [:]
    @ObservationIgnored private var levels: [String: Double]
    @ObservationIgnored private var gains: [String: GainBox] = [:]
    @ObservationIgnored private var lastActive: [String: Date] = [:]
    @ObservationIgnored private var routedIDs: Set<String> = []
    @ObservationIgnored private var draggingApp: String?
    @ObservationIgnored private var pruneTask: Task<Void, Never>?
    @ObservationIgnored private var headphonesTask: Task<Void, Never>?
    @ObservationIgnored private var listeningModeTask: Task<Void, Never>?
    @ObservationIgnored private let conversation = ConversationAwareness()
    @ObservationIgnored private var conversationTask: Task<Void, Never>?
    @ObservationIgnored private var spatialAudioTask: Task<Void, Never>?

    private static let levelsKey = "levels"
    private static let lingerInterval: TimeInterval = 4
    private static let unityThreshold = 0.995
    private static let settleInterval: TimeInterval = 3

    init() {
        levels = UserDefaults.standard.dictionary(forKey: Self.levelsKey) as? [String: Double] ?? [:]
        engine = MixerEngine(
            onProcessesChanged: { [weak self] entries in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.processesChanged(entries) }
                }
            },
            onPermissionDenied: { [weak self] in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.needsPermission = true }
                }
            })

        monitor.onDevicesChanged = { [weak self] in self?.refreshDevices() }
        monitor.onDefaultsChanged = { [weak self] in self?.refreshDevices() }
        monitor.onVolumeChanged = { [weak self] in self?.refreshVolume() }
        monitor.start()
        refreshDevices()
        refreshVolume()

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.applicationsChanged() }
            }
        }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        }

        engine.start()
    }

    func panelDidOpen() {
        if needsPermission, AudioPermission.status == .authorized {
            relaunch()
            return
        }
        refreshDevices()
        refreshVolume()
        engine.setPanelOpen(true)
        headphonesTask?.cancel()
        refreshHeadphones()
        headphonesTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                self?.refreshHeadphones()
            }
        }
    }

    func panelDidClose() {
        engine.setPanelOpen(false)
        headphonesTask?.cancel()
        headphonesTask = nil
        listeningModeTask?.cancel()
        listeningModeError = false
        if !changingConversation { resetConversation() }
        resetSpatialAudio()
    }

    private func resetSpatialAudio() {
        spatialAudioTask?.cancel()
        spatialAudioTask = nil
        changingSpatialAudio = false
        spatialAudioError = false
    }

    func setListeningMode(_ mode: ListeningMode) {
        guard let device = outputs.first(where: { $0.id == selectedOutput }),
              headphones?.modes.contains(mode) == true else { return }
        listeningModeTask?.cancel()
        listeningModeError = !BluetoothHeadphones.setMode(mode, for: device)
        guard !listeningModeError else { return }
        listeningModeTask = Task { [weak self] in
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, !Task.isCancelled, self.selectedOutput == device.id else { return }
                let current = BluetoothHeadphones.listeningMode(for: device)
                if let current { self.headphones?.currentMode = current }
                if current == mode { return }
            }
            self?.listeningModeError = true
        }
    }

    func setConversationAwareness(_ enabled: Bool) {
        guard !changingConversation, let device = outputs.first(where: { $0.id == selectedOutput }),
              headphones?.supportsConversationAwareness == true, HAL.defaultDevice(.output) == device.id else { return }
        updateConversation(for: device, setting: enabled)
    }

    private func resetConversation() {
        conversationTask?.cancel()
        conversationTask = nil
        changingConversation = false
        conversationEnabled = nil
        conversationError = nil
    }

    private func updateConversation(for device: AudioDevice, setting requested: Bool? = nil) {
        conversationTask?.cancel()
        if requested != nil {
            changingConversation = true
            conversationError = nil
        }
        conversationTask = Task { [weak self, conversation] in
            var value = await conversation.isEnabled(for: device)
            if let requested, value != requested, !Task.isCancelled,
               await conversation.set(requested, for: device) {
                for _ in 0..<12 {
                    try? await Task.sleep(for: .milliseconds(125))
                    guard !Task.isCancelled else { return }
                    value = await conversation.isEnabled(for: device)
                    if value == requested { break }
                }
            }
            guard let self, !Task.isCancelled, self.selectedOutput == device.id else { return }
            self.changingConversation = false
            self.conversationTask = nil
            self.conversationEnabled = value
            if value == nil {
                self.conversationError = String(localized: "Couldn’t read Conversation Awareness.")
            } else if let requested, requested != value {
                self.conversationError = String(localized: "Couldn’t change Conversation Awareness.")
            } else {
                self.conversationError = nil
            }
        }
    }

    func setSpatialAudio(_ mode: SpatialAudioMode, session: SpatialAudioState) {
        guard !changingSpatialAudio, session.mode != mode, let device = outputs.first(where: { $0.id == selectedOutput }) else { return }
        spatialAudioError = false
        guard BluetoothHeadphones.setSpatialAudio(mode, session: session, for: device) else {
            refreshHeadphones()
            spatialAudioError = headphones?.spatialAudio == session
            return
        }
        changingSpatialAudio = true
        spatialAudioTask = Task { [weak self] in
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(175))
                guard !Task.isCancelled else { return }
                guard let state = BluetoothHeadphones.spatialAudio(device.id) else { continue }
                if state.processID != session.processID || state.selector != session.selector || state.mode == mode { break }
            }
            guard let self, !Task.isCancelled else { return }
            self.changingSpatialAudio = false
            self.refreshHeadphones()
            if let current = self.headphones?.spatialAudio, self.selectedOutput == device.id,
               current.processID == session.processID, current.selector == session.selector {
                self.spatialAudioError = current.mode != mode
            }
        }
    }

    private func refreshHeadphones() {
        guard !changingSpatialAudio else { return }
        let device = outputs.first(where: { $0.id == selectedOutput })
        let state = device.flatMap { BluetoothHeadphones.state(for: $0) }
        if state?.spatialAudio != headphones?.spatialAudio { spatialAudioError = false }
        if state != headphones { headphones = state }
        if let device, state?.supportsConversationAwareness == true {
            if conversationTask == nil { updateConversation(for: device) }
        } else if conversationTask != nil || conversationEnabled != nil || conversationError != nil {
            resetConversation()
        }
    }

    func shutdown() {
        engine.shutdown()
    }

    func setVolume(_ value: Double) {
        volume = value
        pendingVolume = Float(value)
        flushVolume()
    }

    func setVolumeDragging(_ dragging: Bool) {
        isDraggingVolume = dragging
        if !dragging { refreshVolume() }
    }

    func select(_ device: AudioDevice, direction: AudioDirection) {
        writeQueue.async {
            _ = HAL.setDefaultDevice(device.id, direction)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.refreshDevices()
                    self.refreshVolume()
                }
            }
        }
    }

    func setLevel(_ level: Double, for id: String) {
        let clamped = min(max(level, 0), 1)
        levels[id] = clamped
        gainBox(for: id).value = Self.gain(for: clamped)
        if let index = apps.firstIndex(where: { $0.id == id }) {
            apps[index].level = clamped
        }
        UserDefaults.standard.set(levels.filter { $0.value < Self.unityThreshold }, forKey: Self.levelsKey)
        if (clamped < Self.unityThreshold) != routedIDs.contains(id) {
            updateRoutes()
        }
    }

    func setDragging(_ dragging: Bool, for id: String) {
        draggingApp = dragging ? id : (draggingApp == id ? nil : draggingApp)
        if !dragging {
            updateRoutes()
            rebuildApps()
        }
    }

    func openPermissionSettings() {
        AudioPermission.openSettings()
    }

    private static func gain(for level: Double) -> Float32 {
        Float32(level * level)
    }

    private func gainBox(for id: String) -> GainBox {
        if let box = gains[id] { return box }
        let box = GainBox(Self.gain(for: levels[id] ?? 1))
        gains[id] = box
        return box
    }

    private func flushVolume() {
        guard !isWritingVolume, let value = pendingVolume, let device = selectedOutput else { return }
        pendingVolume = nil
        isWritingVolume = true
        writeQueue.async {
            MasterVolume.setVolume(value, device: device)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.isWritingVolume = false
                    self.flushVolume()
                }
            }
        }
    }

    private func refreshDevices() {
        let newOutputs = HAL.devices(.output)
        let newInputs = HAL.devices(.input)
        if newOutputs != outputs { outputs = newOutputs }
        if newInputs != inputs { inputs = newInputs }
        let output = HAL.defaultDevice(.output)
        let input = HAL.defaultDevice(.input)
        if output != selectedOutput {
            listeningModeTask?.cancel()
            listeningModeError = false
            pendingVolume = nil
            resetConversation()
            resetSpatialAudio()
            selectedOutput = output
        }
        if input != selectedInput { selectedInput = input }
        if headphonesTask != nil { refreshHeadphones() }
    }

    private func refreshVolume() {
        guard let device = HAL.defaultDevice(.output) else {
            canSetVolume = false
            return
        }
        let state = MasterVolume.state(device)
        if state.canSetVolume != canSetVolume { canSetVolume = state.canSetVolume }
        guard !isDraggingVolume, !isWritingVolume, pendingVolume == nil else { return }
        let value = Double(state.volume)
        if abs(value - volume) > 0.0005 { volume = value }
    }

    private func applicationsChanged() {
        resolved.removeAll()
        AppResolver.invalidateIcons()
        processesChanged(entries)
    }

    private func didWake() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.engine.rebuildAll()
            self?.refreshDevices()
            self?.refreshVolume()
        }
    }

    private func resolve(_ entry: AudioProcessEntry, now: Date) -> ResolvedAudioApp? {
        if let cached = resolved[entry.reference], now.timeIntervalSince(cached.seen) > Self.settleInterval {
            return cached.app
        }
        guard let app = AppResolver.resolve(pid: entry.reference.pid, audioBundleID: entry.bundleID) else { return nil }
        resolved[entry.reference] = (app, resolved[entry.reference]?.seen ?? now)
        return app
    }

    private func processesChanged(_ newEntries: [AudioProcessEntry]) {
        entries = newEntries
        let live = Set(newEntries.map(\.reference))
        resolved = resolved.filter { live.contains($0.key) }
        rebuildApps()
        updateRoutes()
    }

    private func groups(now: Date) -> [String: (app: ResolvedAudioApp, processes: Set<AudioProcessReference>, isRunning: Bool)] {
        var result: [String: (app: ResolvedAudioApp, processes: Set<AudioProcessReference>, isRunning: Bool)] = [:]
        let ownPID = getpid()
        for entry in entries where entry.reference.pid != ownPID {
            guard let app = resolve(entry, now: now) else { continue }
            var group = result[app.stableID] ?? (app, [], false)
            group.processes.insert(entry.reference)
            group.isRunning = group.isRunning || entry.isRunningOutput
            result[app.stableID] = group
        }
        return result
    }

    private func rebuildApps() {
        let now = Date()
        let current = groups(now: now)
        for (id, group) in current where group.isRunning { lastActive[id] = now }
        lastActive = lastActive.filter { current[$0.key] != nil && now.timeIntervalSince($0.value) < Self.lingerInterval || $0.key == draggingApp }

        let existing = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        var items: [AppItem] = []
        for id in lastActive.keys {
            if let group = current[id] {
                items.append(AppItem(id: id, name: group.app.displayName, icon: AppResolver.icon(for: group.app, pointSize: 26), level: levels[id] ?? 1))
            } else if let item = existing[id] {
                items.append(item)
            }
        }
        items.sort {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        if items.map(\.id) != apps.map(\.id) || zip(items, apps).contains(where: { $0.name != $1.name || $0.level != $1.level || $0.icon !== $1.icon }) {
            apps = items
        }

        pruneTask?.cancel()
        let lingering = lastActive.filter { current[$0.key]?.isRunning != true && $0.key != draggingApp }
        if let earliest = lingering.values.min() {
            let delay = max(0.1, Self.lingerInterval - now.timeIntervalSince(earliest) + 0.05)
            pruneTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.rebuildApps()
            }
        }
    }

    private func updateRoutes() {
        let current = groups(now: Date())
        var specs: [RouteSpec] = []
        for (id, group) in current {
            let level = levels[id] ?? 1
            let keepsRoute = id == draggingApp && routedIDs.contains(id)
            guard level < Self.unityThreshold || keepsRoute else { continue }
            specs.append(RouteSpec(id: id, processes: group.processes, gain: gainBox(for: id)))
        }
        routedIDs = Set(specs.map(\.id))
        engine.apply(specs)
    }

    private func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? process.run()
        NSApp.terminate(nil)
    }
}
