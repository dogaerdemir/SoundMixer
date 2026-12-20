//
//  MixerContentView.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import CoreAudio
import SwiftUI

struct MixerRootView: View {
    let model: MixerModel
    let dismiss: () -> Void

    var body: some View {
        ScrollView(.vertical) {
            MixerContentView(model: model, dismiss: dismiss)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.never)
        .frame(width: PanelMetrics.width)
    }
}

struct MixerContentView: View {
    let model: MixerModel
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Sound")
                .font(.system(size: 13, weight: .semibold))
                .frame(height: 16)
                .padding(.top, 13)
                .padding(.horizontal, 14)
            VolumeSlider(
                value: Binding(get: { model.volume }, set: { model.setVolume($0) }),
                onEditingChanged: { model.setVolumeDragging($0) })
                .disabled(!model.canSetVolume)
                .padding(.top, 6.5)
                .padding(.leading, 16.5)
                .padding(.trailing, 17)
                .padding(.bottom, 7)
            if !model.apps.isEmpty || model.needsPermission {
                PanelSeparator(inset: 14)
                    .padding(.bottom, 4)
                ForEach(model.apps) { app in
                    AppRow(
                        app: app,
                        level: Binding(get: { app.level }, set: { model.setLevel($0, for: app.id) }),
                        onEditingChanged: { model.setDragging($0, for: app.id) })
                }
                if model.needsPermission {
                    MenuRow(title: String(localized: "Open Audio Recording Settings…")) {
                        model.openPermissionSettings()
                        dismiss()
                    }
                }
                Color.clear.frame(height: 4)
            }
            DeviceSection(title: String(localized: "Output"), devices: model.outputs, selected: model.selectedOutput, battery: model.headphones?.battery ?? []) {
                model.select($0, direction: .output)
            }
            if let headphones = model.headphones {
                if !headphones.modes.isEmpty {
                    PanelSeparator(inset: 14)
                    SectionHeader(title: String(localized: "Listening Mode"))
                    ForEach(headphones.modes) { mode in
                        BadgeRow(symbolName: mode.symbolName, title: mode.title, isSelected: mode == headphones.currentMode) {
                            model.setListeningMode(mode)
                        }
                    }
                    if model.listeningModeError {
                        Text("Couldn’t change the listening mode.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                    }
                    Color.clear.frame(height: 4)
                }
                if headphones.supportsSpatialAudio {
                    PanelSeparator(inset: 14)
                    if let session = headphones.spatialAudio {
                        SectionHeader(title: String(localized: "Spatial Audio"))
                        Picker("Spatial Audio", selection: Binding(get: { session.mode }, set: {
                            model.setSpatialAudio($0, session: session)
                        })) {
                            ForEach(SpatialAudioMode.allCases.filter { $0 != .headTracked || session.allowsHeadTracking }, id: \.self) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .disabled(model.changingSpatialAudio)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        if model.spatialAudioError {
                            Text("Couldn’t confirm the Spatial Audio change.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 14)
                                .padding(.bottom, 6)
                        }
                    } else {
                        HStack {
                            Text("Spatial Audio").fontWeight(.semibold)
                            Spacer()
                            Text("Unavailable")
                        }
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                        .frame(height: 34)
                        .padding(.horizontal, 14)
                    }
                }
                if headphones.supportsConversationAwareness {
                    PanelSeparator(inset: 14)
                    SectionHeader(title: String(localized: "Conversation Awareness"))
                    ForEach([false, true], id: \.self) { enabled in
                        BadgeRow(symbolName: enabled ? "person.wave.2.fill" : "person.fill",
                                 title: enabled ? String(localized: "On") : String(localized: "Off"),
                                 isSelected: model.conversationEnabled == enabled) {
                            model.setConversationAwareness(enabled)
                        }
                        .disabled(model.changingConversation)
                    }
                    if let error = model.conversationError {
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                    }
                    Color.clear.frame(height: 4)
                }
            }
            DeviceSection(title: String(localized: "Input"), devices: model.inputs, selected: model.selectedInput) {
                model.select($0, direction: .input)
            }
            PanelSeparator(inset: 5)
            MenuRow(title: String(localized: "Sound Settings…")) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
                dismiss()
            }
            .padding(.top, 4)
            .padding(.bottom, 6)
        }
        .frame(width: PanelMetrics.width, alignment: .leading)
    }
}

private struct VolumeSlider: View {
    @Binding var value: Double
    let onEditingChanged: (Bool) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "speaker.fill")
                .offset(x: -2.5)
                .frame(width: 9, alignment: .leading)
            Slider(value: $value, in: 0...1, onEditingChanged: onEditingChanged) {
                Text("Sound")
            }
            .labelsHidden()
            .controlSize(.regular)
            .padding(.leading, 7)
            .padding(.trailing, 6.5)
            Image(systemName: "speaker.wave.3.fill")
                .offset(x: -2.5)
                .frame(width: 20.5, alignment: .leading)
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(.secondary)
        .frame(height: 22)
    }
}

private struct AppRow: View {
    let app: AppItem
    @Binding var level: Double
    let onEditingChanged: (Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: app.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Slider(value: $level, in: 0...1, onEditingChanged: onEditingChanged) {
                    Text(app.name)
                }
                .labelsHidden()
                .controlSize(.regular)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 17)
        .frame(height: 46)
    }
}

private struct DeviceSection: View {
    let title: String
    let devices: [AudioDevice]
    let selected: AudioObjectID?
    var battery: [BatteryLevel] = []
    let select: (AudioDevice) -> Void

    var body: some View {
        if !devices.isEmpty {
            PanelSeparator(inset: 14)
            SectionHeader(title: title)
            ForEach(devices) { device in
                BadgeRow(symbolName: device.symbolName, title: device.name, isSelected: device.id == selected, battery: device.id == selected ? battery : []) {
                    select(device)
                }
            }
            Color.clear.frame(height: 4)
        }
    }
}

private struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(height: 15)
            .padding(.top, 8.5)
            .padding(.bottom, 2.5)
            .padding(.horizontal, 14)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct BadgeRow: View {
    let symbolName: String
    let title: String
    let isSelected: Bool
    var battery: [BatteryLevel] = []
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbolName)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.1))))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.system(size: 13))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !battery.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(battery) { level in
                                HStack(spacing: 3) {
                                    Image(systemName: level.symbolName)
                                    Text(Double(level.percent) / 100, format: .percent.precision(.fractionLength(0)))
                                        .monospacedDigit()
                                }
                            }
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(height: battery.isEmpty ? 34 : 40)
            .modifier(RowHighlight())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

private struct MenuRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .modifier(RowHighlight())
        }
        .buttonStyle(.plain)
    }
}

private struct PanelSeparator: View {
    let inset: CGFloat

    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.1))
            .frame(height: 1)
            .padding(.horizontal, inset)
    }
}

private struct RowHighlight: ViewModifier {
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(isHovering ? 0.1 : 0)))
            .padding(.horizontal, 5)
            .onHover { isHovering = $0 }
    }
}
