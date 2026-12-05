import ObsbotKit
import ServiceManagement
import SwiftUI

@main
struct ObsbotMenuApp: App {
    @StateObject private var model = CameraModel()

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(model)
        } label: {
            Image(systemName: model.tracking ? "web.camera.fill" : "web.camera")
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuView: View {
    @EnvironmentObject var model: CameraModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.hasCamera {
                Divider()
                trackingSection
                Divider()
                manualSection
                Divider()
                imageSection
            }
            if let err = model.error {
                Text(err).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    // MARK: sections

    private var header: some View {
        HStack {
            if model.cameras.count > 1 {
                Picker("", selection: Binding(
                    get: { model.selectedID ?? 0 },
                    set: { model.select($0) })
                ) {
                    ForEach(model.cameras) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
            } else {
                Text(model.cameraName).font(.headline)
            }
            Spacer()
            Circle()
                .fill(model.hasCamera ? (model.tracking ? Color.green : Color.secondary) : Color.red)
                .frame(width: 8, height: 8)
                .help(model.hasCamera ? (model.tracking ? "Tracking" : "Tracking off") : "Not connected")
        }
    }

    private var trackingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("AI tracking", isOn: Binding(get: { model.tracking }, set: { model.setTracking($0) }))
                .toggleStyle(.switch)
            Picker("Framing", selection: Binding(
                get: { model.status?.framing ?? .off },
                set: { model.setFraming($0) })
            ) {
                Text("Close-up").tag(Framing.closeUp)
                Text("Upper body").tag(Framing.upperBody)
                Text("Group").tag(Framing.group)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .opacity(model.tracking ? 1 : 0.6)
        }
    }

    private var manualSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Manual framing").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Hold this shot") { model.holdFraming() }
                    .disabled(!model.tracking)
                    .help("Turn tracking off and keep the current framing")
            }
            HStack(alignment: .center, spacing: 14) {
                dpad
                VStack(alignment: .leading, spacing: 2) {
                    Text("Zoom \(Int(model.zoom))").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $model.zoom, in: model.zoomRange) { editing in
                        if !editing { model.applyZoom() }
                    }
                }
            }
        }
    }

    private var dpad: some View {
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            GridRow {
                Color.clear.frame(width: 26, height: 22)
                arrow("chevron.up") { model.nudge(pan: 0, tilt: 1) }
                Color.clear.frame(width: 26, height: 22)
            }
            GridRow {
                arrow("chevron.left") { model.nudge(pan: -1, tilt: 0) }
                arrow("scope") { model.recenter() }.help("Center")
                arrow("chevron.right") { model.nudge(pan: 1, tilt: 0) }
            }
            GridRow {
                Color.clear.frame(width: 26, height: 22)
                arrow("chevron.down") { model.nudge(pan: 0, tilt: -1) }
                Color.clear.frame(width: 26, height: 22)
            }
        }
    }

    private func arrow(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 18, height: 14)
        }
        .buttonRepeatBehavior(.enabled)
    }

    private var imageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("HDR", isOn: Binding(get: { model.status?.hdr ?? false }, set: { model.setHDR($0) }))
                .toggleStyle(.switch)

            HStack {
                Text("White balance")
                Spacer()
                Toggle("Auto", isOn: Binding(get: { model.wbAuto }, set: { model.setWBAuto($0) }))
                    .toggleStyle(.checkbox)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(model.wbAuto ? "Auto" : "\(Int(model.wbKelvin)) K")
                    .font(.caption).foregroundStyle(.secondary)
                Slider(value: $model.wbKelvin, in: model.wbRange) { editing in
                    if !editing { model.applyKelvin() }
                }
                // The Kelvin value describes the room's light; the camera compensates.
                // Low K = image shifts cooler, high K = image shifts warmer.
                LinearGradient(colors: [Color(red: 0.55, green: 0.7, blue: 1.0), .white,
                                        Color(red: 1.0, green: 0.78, blue: 0.45)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 4)
                    .clipShape(Capsule())
                    .opacity(model.wbAuto ? 0.4 : 1)
                HStack {
                    Text("cooler look").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("warmer look").font(.caption2).foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    preset("Lamp", 3200, "Indoor / evening light (≈3200 K)")
                    preset("Daylight", 5000, "Window or daylight bulbs (≈5000 K)")
                    preset("Shade", 6500, "Overcast or bluish light (≈6500 K)")
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Brightness \(Int(model.brightness))").font(.caption).foregroundStyle(.secondary)
                Slider(value: $model.brightness, in: model.brightnessRange) { editing in
                    if !editing { model.applyBrightness() }
                }
            }
        }
    }

    private func preset(_ name: String, _ k: Double, _ help: String) -> some View {
        Button(name) { model.setKelvinPreset(k) }
            .controlSize(.small)
            .help(help)
    }

    private var footer: some View {
        HStack {
            LaunchAtLoginToggle()
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
    }
}

struct LaunchAtLoginToggle: View {
    @State private var enabled = SMAppService.mainApp.status == .enabled

    var body: some View {
        Toggle("Open at login", isOn: Binding(
            get: { enabled },
            set: { on in
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    NSLog("Open at login: \(error)")
                }
                enabled = SMAppService.mainApp.status == .enabled
            })
        )
        .toggleStyle(.checkbox)
        .controlSize(.small)
    }
}
