import Foundation

/// Titles and identifiers for the Help menu. The app builds the menu from these.
public enum HelpMenuCatalog {
    public static let menuTitle = "Help"
    public static let exportDebugLogTitle = "Export Debug Log…"
    public static let licensesTitle = "Third-Party Licenses"
    public static let exportDebugLogID = "cueflux.menu.exportDebugLog"
    public static let licensesID = "cueflux.menu.thirdPartyLicenses"

    /// Menu item titles in the order they appear.
    public static let itemTitles = [exportDebugLogTitle, licensesTitle]
}
