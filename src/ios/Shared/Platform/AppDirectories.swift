import Foundation

/// The app's data directories, on iOS and macOS. Use these instead of
/// `FileManager.default.urls(for:in:)` / `NSHomeDirectory()` in shared code.
///
/// iOS: the same URLs as before (the app sandbox). macOS: one root,
/// ~/Library/Application Support/<bundle id>/, laid out like the iOS sandbox
/// (Documents/, Library/, Library/Application Support/); caches in
/// ~/Library/Caches/<bundle id>/. Never the user's own ~/Documents.
/// The paths come from MinisAppDirectories.m, which Objective-C code calls
/// directly.
enum AppDirectories {
    /// iOS `.documentDirectory`.
    static var documents: URL { URL(fileURLWithPath: MinisDocumentsDirectory(), isDirectory: true) }
    /// iOS `.libraryDirectory`.
    static var library: URL { URL(fileURLWithPath: MinisLibraryDirectory(), isDirectory: true) }
    /// iOS `.applicationSupportDirectory`.
    static var applicationSupport: URL { URL(fileURLWithPath: MinisApplicationSupportDirectory(), isDirectory: true) }
    /// iOS `.cachesDirectory`.
    static var caches: URL { URL(fileURLWithPath: MinisCachesDirectory(), isDirectory: true) }
    /// iOS `NSHomeDirectory()` (the sandbox root); macOS the data root.
    static var home: String { MinisHomeDirectory() }

    // The standalone build has no sharing extensions. Pin the same private
    // root as GroupFix V2, even if the signer grants unrelated App Groups.
    static let minisDataRoot: URL = {
        let group = "group.com.minismod"
        #if !MINIS_SIDELOAD
        if let native = appGroupContainer(group) { return native }
        #endif
        let root = library.appendingPathComponent("AppGroupFallback", isDirectory: true)
            .appendingPathComponent(group, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        } catch {
            NSLog("[Minis] Could not prepare private data directory (%ld)", (error as NSError).code)
        }
        return root
    }()

    /// The App Group container (`group.com.minismod`). iOS: the system's
    /// group container, unchanged. macOS: <root>/AppGroup - the native app has
    /// no app group, and ~/Library/Group Containers/group.com.minismod
    /// belongs to the iPad app installed on the same Mac, whose data must not
    /// be read or written here.
    static func appGroupContainer(_ groupID: String) -> URL? {
        #if os(iOS)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        #else
        let url = URL(fileURLWithPath: MinisHomeDirectory(), isDirectory: true)
            .appendingPathComponent("AppGroup", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
        #endif
    }
}
