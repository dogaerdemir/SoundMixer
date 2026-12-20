//
//  HardwareMonitor.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import AudioToolbox
import CoreAudio
import Foundation

@MainActor
final class HardwareMonitor {
    var onDevicesChanged: (() -> Void)?
    var onDefaultsChanged: (() -> Void)?
    var onVolumeChanged: (() -> Void)?

    private var systemObservers: [PropertyObserver] = []
    private var deviceObservers: [AudioObjectID: [PropertyObserver]] = [:]
    private var outputObservers: [PropertyObserver] = []
    private var observedOutput: AudioObjectID?

    func start() {
        systemObservers.forEach { $0.invalidate() }
        systemObservers = [
            observer(HAL.system, HAL.address(kAudioHardwarePropertyDevices)) { $0.devicesChanged() },
            observer(HAL.system, HAL.address(kAudioHardwarePropertyDefaultOutputDevice)) { $0.defaultsChanged() },
            observer(HAL.system, HAL.address(kAudioHardwarePropertyDefaultInputDevice)) { $0.defaultsChanged() },
            observer(HAL.system, HAL.address(kAudioHardwarePropertyServiceRestarted)) { $0.serviceRestarted() }
        ]
        observeDevices()
        observeOutput()
    }

    private func observer(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ action: @escaping @MainActor (HardwareMonitor) -> Void) -> PropertyObserver {
        PropertyObserver(object: object, address: address, queue: .main) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                action(self)
            }
        }
    }

    private func serviceRestarted() {
        deviceObservers.values.joined().forEach { $0.invalidate() }
        deviceObservers.removeAll()
        observedOutput = nil
        start()
        onDevicesChanged?()
        onDefaultsChanged?()
        onVolumeChanged?()
    }

    private func devicesChanged() {
        observeDevices()
        onDevicesChanged?()
    }

    private func defaultsChanged() {
        observeOutput()
        onDefaultsChanged?()
        onVolumeChanged?()
    }

    private func observeDevices() {
        let devices = HAL.deviceIDs().filter { !HAL.isPrivateAggregate($0) }
        let live = Set(devices)
        for (device, observers) in deviceObservers where !live.contains(device) {
            observers.forEach { $0.invalidate() }
            deviceObservers[device] = nil
        }
        for device in devices where deviceObservers[device] == nil {
            let addresses = [
                HAL.address(kAudioObjectPropertyName),
                HAL.address(kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput),
                HAL.address(kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeInput),
                HAL.address(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeOutput),
                HAL.address(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput)
            ]
            deviceObservers[device] = addresses.map { address in
                observer(device, address) { $0.onDevicesChanged?() }
            }
        }
    }

    private func observeOutput() {
        let device = HAL.defaultDevice(.output)
        guard device != observedOutput else { return }
        observedOutput = device
        outputObservers.forEach { $0.invalidate() }
        outputObservers = []
        guard let device else { return }
        let output = kAudioObjectPropertyScopeOutput
        var addresses = [
            HAL.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, output),
            HAL.address(kAudioDevicePropertyVolumeScalar, output),
            HAL.address(kAudioDevicePropertyMute, output)
        ]
        let preferred = HAL.array(device, HAL.address(kAudioDevicePropertyPreferredChannelsForStereo, output), of: UInt32.self)
        for channel in preferred.isEmpty ? [1, 2] : preferred {
            addresses.append(HAL.address(kAudioDevicePropertyVolumeScalar, output, channel))
            addresses.append(HAL.address(kAudioDevicePropertyMute, output, channel))
        }
        outputObservers = addresses.filter { HAL.has(device, $0) }.map { address in
            observer(device, address) { $0.onVolumeChanged?() }
        }
    }
}
