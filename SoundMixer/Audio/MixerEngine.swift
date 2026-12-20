//
//  MixerEngine.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import CoreAudio
import Foundation

struct AudioProcessEntry: Hashable, Sendable {
    let reference: AudioProcessReference
    let bundleID: String
    let isRunningOutput: Bool
    let outputDevices: [AudioObjectID]
}

struct RouteSpec: Sendable {
    let id: String
    let processes: Set<AudioProcessReference>
    let gain: GainBox
}

final class MixerEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.dogaerdemir.SoundMixer.engine", qos: .userInitiated)
    private let onProcessesChanged: @Sendable ([AudioProcessEntry]) -> Void
    private let onPermissionDenied: @Sendable () -> Void

    private var systemObservers: [PropertyObserver] = []
    private var processObservers: [AudioObjectID: [PropertyObserver]] = [:]
    private var deviceObservers: [String: PropertyObserver] = [:]
    private var entries: [AudioProcessEntry] = []
    private var specs: [String: RouteSpec] = [:]
    private var routes: [String: AppRoute] = [:]
    private var failures: [String: Int] = [:]
    private var permissionDenied = false
    private var isPanelOpen = false
    private var timer: DispatchSourceTimer?
    private var timerInterval: TimeInterval = 0
    private var scanScheduled = false

    private static let idleStopDelay: TimeInterval = 5
    private static let maxFailures = 3

    init(onProcessesChanged: @escaping @Sendable ([AudioProcessEntry]) -> Void, onPermissionDenied: @escaping @Sendable () -> Void) {
        self.onProcessesChanged = onProcessesChanged
        self.onPermissionDenied = onPermissionDenied
    }

    func start() {
        queue.async {
            self.observeSystem()
            self.scan(force: true)
            self.updateTimer()
        }
    }

    func apply(_ newSpecs: [RouteSpec]) {
        queue.async {
            let updated = Dictionary(uniqueKeysWithValues: newSpecs.map { ($0.id, $0) })
            for id in self.failures.keys where updated[id] == nil { self.failures[id] = nil }
            self.specs = updated
            self.reconcile()
        }
    }

    func setPanelOpen(_ open: Bool) {
        queue.async {
            self.isPanelOpen = open
            if open { self.scan(force: true) }
            self.updateTimer()
        }
    }

    func rebuildAll() {
        queue.async {
            self.removeAllRoutes()
            self.failures.removeAll()
            self.scan(force: true)
            self.reconcile()
        }
    }

    func shutdown() {
        queue.sync {
            self.timer?.cancel()
            self.timer = nil
            self.specs.removeAll()
            self.removeAllRoutes()
        }
    }

    private func observeSystem() {
        systemObservers.forEach { $0.invalidate() }
        let scanSelectors = [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultOutputDevice]
        systemObservers = scanSelectors.map { selector in
            PropertyObserver(object: HAL.system, address: HAL.address(selector), queue: queue) { [weak self] in
                self?.scheduleScan()
            }
        }
        systemObservers.append(PropertyObserver(object: HAL.system, address: HAL.address(kAudioHardwarePropertyServiceRestarted), queue: queue) { [weak self] in
            self?.serviceRestarted()
        })
    }

    private func serviceRestarted() {
        processObservers.values.joined().forEach { $0.invalidate() }
        processObservers.removeAll()
        removeAllRoutes()
        failures.removeAll()
        observeSystem()
        scan(force: true)
        reconcile()
    }

    private func scheduleScan() {
        guard !scanScheduled else { return }
        scanScheduled = true
        queue.async {
            self.scanScheduled = false
            self.scan(force: false)
            self.reconcile()
        }
    }

    private func scan(force: Bool) {
        let ownAggregates = Set(routes.values.map(\.aggregate))
        let objects = HAL.array(HAL.system, HAL.address(kAudioHardwarePropertyProcessObjectList), of: AudioObjectID.self)
        var scanned: [AudioProcessEntry] = []
        for object in objects {
            guard let pid = HAL.value(object, HAL.address(kAudioProcessPropertyPID), default: pid_t(-1)), pid > 0 else { continue }
            let running = (HAL.value(object, HAL.address(kAudioProcessPropertyIsRunningOutput), default: UInt32(0)) ?? 0) != 0
            let devices = HAL.array(object, HAL.address(kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput), of: AudioObjectID.self)
                .filter { !ownAggregates.contains($0) }
            scanned.append(AudioProcessEntry(
                reference: AudioProcessReference(objectID: object, pid: pid),
                bundleID: HAL.string(object, HAL.address(kAudioProcessPropertyBundleID)) ?? "",
                isRunningOutput: running,
                outputDevices: devices))
        }

        let live = Set(objects)
        for (object, observers) in processObservers where !live.contains(object) {
            observers.forEach { $0.invalidate() }
            processObservers[object] = nil
        }
        for object in objects where processObservers[object] == nil {
            let addresses = [
                HAL.address(kAudioProcessPropertyIsRunning),
                HAL.address(kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput)
            ]
            processObservers[object] = addresses.map { address in
                PropertyObserver(object: object, address: address, queue: queue) { [weak self] in
                    self?.scheduleScan()
                }
            }
        }

        guard force || scanned != entries else { return }
        entries = scanned
        onProcessesChanged(scanned)
    }

    private func targetDevice(for spec: RouteSpec, current: AppRoute?) -> (device: AudioObjectID, followsDefault: Bool)? {
        let defaultDevice = HAL.defaultDevice(.output)
        let used = Set(entries.filter { $0.isRunningOutput && spec.processes.contains($0.reference) }.flatMap(\.outputDevices))
            .filter { !HAL.streams($0, kAudioObjectPropertyScopeOutput).isEmpty && !HAL.isPrivateAggregate($0) }
        if used.count == 1, let device = used.first {
            return (device, device == defaultDevice)
        }
        if let current, !current.followsDefault,
           (HAL.value(current.deviceID, HAL.address(kAudioDevicePropertyDeviceIsAlive), default: UInt32(0)) ?? 0) != 0 {
            return (current.deviceID, false)
        }
        guard let defaultDevice else { return nil }
        return (defaultDevice, true)
    }

    private func reconcile() {
        for (id, route) in routes where specs[id] == nil {
            remove(route, id: id)
        }
        for (id, spec) in specs {
            let existing = routes[id]
            guard let target = targetDevice(for: spec, current: existing) else {
                if let existing { remove(existing, id: id) }
                continue
            }
            if let existing {
                if existing.deviceID == target.device, existing.deviceUID == HAL.uid(target.device), existing.update(processes: spec.processes) {
                    existing.followsDefault = target.followsDefault
                    continue
                }
                remove(existing, id: id)
            }
            build(spec, target: target)
        }
        updateRunning()
        updateTimer()
    }

    private func build(_ spec: RouteSpec, target: (device: AudioObjectID, followsDefault: Bool)) {
        guard !permissionDenied, failures[spec.id, default: 0] < Self.maxFailures else { return }
        do {
            let route = try AppRoute(name: spec.id, processes: spec.processes, deviceID: target.device, followsDefault: target.followsDefault, gain: spec.gain)
            routes[spec.id] = route
            if deviceObservers[route.deviceUID] == nil {
                deviceObservers[route.deviceUID] = PropertyObserver(object: route.deviceID, address: HAL.address(kAudioDevicePropertyNominalSampleRate), queue: queue) { [weak self] in
                    self?.deviceFormatChanged(uid: route.deviceUID)
                }
            }
        } catch RouteError.permissionDenied {
            permissionDenied = true
            onPermissionDenied()
        } catch RouteError.noProcesses {
            return
        } catch {
            failures[spec.id, default: 0] += 1
        }
    }

    private func deviceFormatChanged(uid: String) {
        for (id, route) in routes where route.deviceUID == uid {
            remove(route, id: id)
        }
        reconcile()
    }

    private func remove(_ route: AppRoute, id: String) {
        route.teardown()
        routes[id] = nil
        let uid = route.deviceUID
        if !routes.values.contains(where: { $0.deviceUID == uid }) {
            deviceObservers[uid]?.invalidate()
            deviceObservers[uid] = nil
        }
    }

    private func removeAllRoutes() {
        routes.values.forEach { $0.teardown() }
        routes.removeAll()
        deviceObservers.values.forEach { $0.invalidate() }
        deviceObservers.removeAll()
    }

    private func updateRunning() {
        let running = Set(entries.filter(\.isRunningOutput).map(\.reference))
        let now = DispatchTime.now()
        for (id, route) in routes {
            if !route.processes.isDisjoint(with: running) {
                route.idleSince = nil
                if !route.isStarted, !route.start() {
                    failures[id, default: 0] += 1
                    remove(route, id: id)
                }
            } else if route.isStarted {
                if let idleSince = route.idleSince {
                    if now >= idleSince + Self.idleStopDelay { route.stop() }
                } else {
                    route.idleSince = now
                }
            }
        }
    }

    private func checkStalls() {
        var stalled: [String] = []
        for (id, route) in routes where route.isStarted && route.idleSince == nil {
            let count = route.renderCount
            if count == route.lastRenderCount {
                route.stalledTicks += 1
                if route.stalledTicks >= 3 { stalled.append(id) }
            } else {
                route.stalledTicks = 0
            }
            route.lastRenderCount = count
        }
        guard !stalled.isEmpty else { return }
        for id in stalled {
            failures[id, default: 0] += 1
            if let route = routes[id] { remove(route, id: id) }
        }
        reconcile()
    }

    private func updateTimer() {
        let interval: TimeInterval = (isPanelOpen || !routes.isEmpty) ? 0.5 : 2
        guard interval != timerInterval else { return }
        timerInterval = interval
        timer?.cancel()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(Int(interval * 100)))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.scan(force: false)
            if !self.permissionDenied && self.specs.keys.contains(where: {
                self.routes[$0] == nil && self.failures[$0, default: 0] < Self.maxFailures
            }) {
                self.reconcile()
            } else {
                self.updateRunning()
            }
            self.checkStalls()
        }
        source.resume()
        timer = source
    }
}
