import ObsbotKit
import ServiceManagement
import SwiftUI

@main
struct WebcamControlApp: App {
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
                framingSection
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
        .background(TopAnchor())
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    // MARK: sections

    private var header: some View {
        HStack {
            if model.cameras.count > 1 {
                Picker("", selection: Binding(
                    get: { model.currentID },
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
                .help(model.hasCamera ? (model.tracking ? "AI tracking" : "Manual") : "Not connected")
        }
    }

    private enum Mode: Hashable { case ai, manual }

    /// AI tracking and manual aim are mutually exclusive, so one control picks
    /// the mode and only that mode's controls are shown.
    private var framingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.aiSupported {
                Picker("Mode", selection: Binding<Mode>(
                    get: { model.tracking ? .ai : .manual },
                    set: { $0 == .ai ? model.setTracking(true) : model.holdFraming() })
                ) {
                    Text("AI tracking").tag(Mode.ai)
                    Text("Manual").tag(Mode.manual)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } else {
                Text("AI tracking isn't available for this model yet")
                    .font(.caption).foregroundStyle(.secondary)
            }

            // Both panels always occupy layout so switching modes never resizes the window.
            ZStack(alignment: .topLeading) {
                HStack(alignment: .top, spacing: 14) {
                    Picker("Framing", selection: Binding(
                        get: { model.status?.framing ?? .off },
                        set: { model.setFraming($0) })
                    ) {
                        ForEach(model.framingModes, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                    .fixedSize()
                    if model.zoomInAIMode { zoomSlider }
                }
                .opacity(model.tracking ? 1 : 0)
                .allowsHitTesting(model.tracking)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 14) {
                        dpad
                        zoomSlider
                    }
                    // Stored as "follows mirrored preview" (default on); on reverses that.
                    SwitchRow(title: "Reverse left/right", isOn: Binding(
                        get: { !model.panFollowsMirroredPreview },
                        set: { model.panFollowsMirroredPreview = !$0 }))
                        .help("Swap which way the left and right arrows aim, here and on the Stream Deck. Turn on if they feel backwards in your video app's preview.")
                }
                .opacity(model.tracking ? 0 : 1)
                .allowsHitTesting(!model.tracking)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var zoomSlider: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Zoom \(Int(model.zoom))").font(.caption).foregroundStyle(.secondary)
            Slider(value: $model.zoom, in: model.zoomRange) { editing in
                if !editing { model.applyZoom() }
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
        VStack(alignment: .leading, spacing: 10) {
            if model.hdrSupported {
                switchRow("HDR", detail: nil,
                          isOn: Binding(get: { model.status?.hdr ?? false }, set: { model.setHDR($0) }))
            }

            switchRow("Auto white balance", detail: model.wbAuto ? nil : "\(Int(model.wbKelvin)) K",
                      isOn: Binding(get: { model.wbAuto }, set: { model.setWBAuto($0) }))
            if !model.wbAuto {
                VStack(alignment: .leading, spacing: 2) {
                    Slider(value: $model.wbKelvin, in: model.wbRange) { editing in
                        if !editing { model.applyKelvin() }
                    }
                    // Kelvin describes the room's light; the camera compensates.
                    // Low K = image shifts cooler, high K = warmer.
                    LinearGradient(colors: [Color(red: 0.55, green: 0.7, blue: 1.0), .white,
                                            Color(red: 1.0, green: 0.78, blue: 0.45)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 4)
                        .clipShape(Capsule())
                    HStack {
                        Text("cooler").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text("warmer").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            switchRow("Auto brightness", detail: model.brightnessAuto ? nil : "\(Int(model.brightness))",
                      isOn: Binding(get: { model.brightnessAuto }, set: { model.setBrightnessAuto($0) }))
            if !model.brightnessAuto {
                Slider(value: $model.brightness, in: model.brightnessRange) { editing in
                    if !editing { model.applyBrightness() }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if model.focusSupported {
                switchRow("Auto focus", detail: model.focusAuto ? nil : "\(Int(model.focus))",
                          isOn: Binding(get: { model.focusAuto }, set: { model.setFocusAuto($0) }))
                if !model.focusAuto {
                    Slider(value: $model.focus, in: model.focusRange) { editing in
                        if !editing { model.applyFocus() }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .animation(.easeInOut(duration: 0.18), value: model.focusAuto)
        .animation(.easeInOut(duration: 0.18), value: model.wbAuto)
        .animation(.easeInOut(duration: 0.18), value: model.brightnessAuto)
    }

    private func switchRow(_ title: String, detail: String?, isOn: Binding<Bool>) -> some View {
        SwitchRow(title: title, detail: detail, isOn: isOn)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            LaunchAtLoginToggle()
            HStack {
                versionButton
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
    }

    /// Opens the Releases page in the browser. The app itself never goes online,
    /// so it can't tell whether an update exists.
    private var versionButton: some View {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return Button {
            NSWorkspace.shared.open(URL(string: "https://github.com/markcsegal/webcam-control/releases/latest")!)
        } label: {
            HStack(spacing: 3) {
                Text(version.map { "v\($0)" } ?? "dev")
                Image(systemName: "arrow.up.right")
            }
        }
        .buttonStyle(.link) // link color, so it reads as clickable
        .font(.caption)
        .help("Check for updates")
        .accessibilityHint("Check for updates")
    }
}

/// AppKit windows resize from their bottom-left origin, so when the panel's
/// content shrinks or grows the top edge drifts away from the menu bar. This
/// re-pins the window's top edge to the bottom of the menu bar after every
/// resize or move. It always uses the screen's live menu bar edge and never a
/// remembered position: a remembered top can go stale (e.g. after the camera
/// picker appears) and would keep the panel stuck a row too low.
struct TopAnchor: NSViewRepresentable {
    final class Coordinator {
        var observers: [NSObjectProtocol] = []
        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { attach(v, context.coordinator) }
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { Self.pin(v.window) }
    }

    private func attach(_ v: NSView, _ c: Coordinator) {
        guard let w = v.window, c.observers.isEmpty else { return }
        let names = [NSWindow.didResizeNotification, NSWindow.didMoveNotification,
                     NSWindow.didBecomeKeyNotification, NSWindow.didChangeScreenNotification]
        for name in names {
            c.observers.append(NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { _ in
                Self.pin(w)
            })
        }
        Self.pin(w)
    }

    /// Bottom edge of the menu bar on the window's screen.
    private static func menuBarBottom(_ screen: NSScreen) -> CGFloat { screen.visibleFrame.maxY }

    private static func pin(_ w: NSWindow?) {
        guard let w, let screen = w.screen else { return }
        let top = menuBarBottom(screen)
        guard abs(w.frame.maxY - top) > 0.5 else { return }
        w.setFrameOrigin(NSPoint(x: w.frame.minX, y: top - w.frame.height))
    }
}

struct LaunchAtLoginToggle: View {
    @State private var enabled = SMAppService.mainApp.status == .enabled

    var body: some View {
        SwitchRow(title: "Open at login", isOn: Binding(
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
    }
}

/// Label on the left, mini switch on the right: the one row style for every on/off setting.
struct SwitchRow: View {
    let title: String
    var detail: String? = nil
    let isOn: Binding<Bool>

    var body: some View {
        HStack {
            Text(title)
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
    }
}
