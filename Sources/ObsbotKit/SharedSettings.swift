import Foundation

/// Preferences shared by the menu app, Stream Deck plugin and CLI. Stored in the
/// menu app's defaults domain so every component sees the same values.
public enum SharedSettings {
    public static let domain = "io.github.markcsegal.webcam-control"
    static var defaults: UserDefaults { UserDefaults(suiteName: domain) ?? .standard }

    /// Camera chosen in the menu app (persistent ID); the Stream Deck follows it.
    public static var selectedCamera: String? {
        get { defaults.string(forKey: "selectedCamera") }
        set { defaults.set(newValue, forKey: "selectedCamera") }
    }

    /// One-time copy of settings from the pre-release placeholder domain.
    public static func migrateIfNeeded() {
        let d = defaults
        guard !d.bool(forKey: "migratedFromLocal"), let old = UserDefaults(suiteName: "local.webcam-control") else { return }
        for key in ["selectedCamera", "panFollowsMirroredPreview"] where d.object(forKey: key) == nil {
            if let v = old.object(forKey: key) { d.set(v, forKey: key) }
        }
        d.set(true, forKey: "migratedFromLocal")
    }

    /// Last AI framing mode per camera, for models that don't remember it
    /// themselves (Tiny 3), so "tracking on" resumes it.
    public static func lastFraming(for cameraID: String) -> Framing? {
        defaults.string(forKey: "lastFraming." + cameraID).flatMap(Framing.init(rawValue:))
    }

    public static func setLastFraming(_ f: Framing, for cameraID: String) {
        guard f != .off else { return }
        defaults.set(f.rawValue, forKey: "lastFraming." + cameraID)
    }

    /// The mode most recently sent to a camera, including off, and when (Tiny 3).
    /// Its status lags a command (old mode, then 06) for a few seconds; see aiStatus.
    public static func requestedFraming(for cameraID: String) -> (framing: Framing, at: Date)? {
        guard let raw = defaults.string(forKey: "requestedFraming." + cameraID),
              let f = Framing(rawValue: raw) else { return nil }
        return (f, Date(timeIntervalSince1970: defaults.double(forKey: "requestedFramingAt." + cameraID)))
    }

    public static func setRequestedFraming(_ f: Framing, for cameraID: String) {
        defaults.set(f.rawValue, forKey: "requestedFraming." + cameraID)
        defaults.set(Date().timeIntervalSince1970, forKey: "requestedFramingAt." + cameraID)
    }

    /// Left/right arrows follow a mirrored self-view (what video apps show by
    /// default), so "right" moves the picture the way it looks in the preview.
    /// Turn off for an un-mirrored preview. Default: on.
    public static var panFollowsMirroredPreview: Bool {
        get { defaults.object(forKey: "panFollowsMirroredPreview") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "panFollowsMirroredPreview") }
    }
}
