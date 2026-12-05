import Foundation

/// Preferences shared by the menu app, Stream Deck plugin and CLI. Stored in the
/// menu app's defaults domain so every component sees the same values.
public enum SharedSettings {
    public static let domain = "local.webcam-control"
    static var defaults: UserDefaults { UserDefaults(suiteName: domain) ?? .standard }

    /// Left/right arrows follow a mirrored self-view (what video apps show by
    /// default), so "right" moves the picture the way it looks in the preview.
    /// Turn off for an un-mirrored preview. Default: on.
    public static var panFollowsMirroredPreview: Bool {
        get { defaults.object(forKey: "panFollowsMirroredPreview") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "panFollowsMirroredPreview") }
    }
}
