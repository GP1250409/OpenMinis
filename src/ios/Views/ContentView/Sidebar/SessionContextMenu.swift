//
//  SessionContextMenu.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  The session row's context menu: a closure-free, Equatable view (MenuKey +
//  SessionMenuActionChannel) so SwiftUI skips rebuilding it and no captured
//  ContentView can dangle.
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI

// MARK: - Equatable-gated context menu

/// [T-ios-sidebar-contextmenu-memory] + [T-ios-crash-contextmenu-uaf]
///
/// Concrete, closure-free replacement for the old generic EquatableMenuContent.
/// The previous design stored a `@ViewBuilder () -> Content` closure that
/// captured ContentView's `self`; Equatable compared only the key, so SwiftUI
/// retained the OLD instance (and its stale closure) when the key was unchanged.
/// During attribute-graph transactions, `assignWithCopy` of the struct
/// retain/released the closure whose captures had already been deallocated →
/// use-after-free → KERN_PROTECTION_FAILURE (appears as CODESIGNING/Invalid
/// Page because the CPU jumped to a freed stack address).
///
/// This replacement stores ONLY value types (MenuKey) plus a stable class
/// reference (SessionMenuActionChannel, backed by @State in ContentView — alive
/// for the view-graph lifetime). `body` builds the menu from key fields +
/// singleton data; actions go through the channel. No escaping closure, no
/// captured `self`, nothing to dangle.
///
/// Memory optimization preserved: `.equatable()` at the call site still skips
/// `body` when the key is unchanged, so the 8+ Button/Menu/Label tree is NOT
/// rebuilt on every sidebar body pass.
struct SessionContextMenu: View, Equatable {
    let key: MenuKey
    let actions: SessionMenuActionChannel

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.key == rhs.key }

    var body: some View {
        // [FEAT-261024-04] Read state by hand: an unread chat can be marked
        // read without opening it, any other one put back as unread to come
        // back to later (it goes to the top of the Unread section).
        Button {
            actions.send(key.unread ? .markRead(key.sid) : .markUnread(key.sid))
        } label: {
            Label(LocalizedStringKey(key.unread ? "Mark as Read" : "Mark as Unread"),
                  minisSymbol: key.unread ? "envelope.open" : "envelope.badge")
        }
        Button {
            actions.send(.togglePin(key.sid))
        } label: {
            Label(LocalizedStringKey(key.pinned ? "Unpin" : "Pin"),
                  minisSymbol: key.pinned ? "pin.slash" : "pin")
        }
        Menu {
            Button {
                actions.send(.exportJSON(key.sid))
            } label: {
                Label("JSON", minisSymbol: "doc.text")
            }
            Button {
                actions.send(.exportText(key.sid))
            } label: {
                Label("Plain Text", minisSymbol: "text.alignleft")
            }
        } label: {
            Label("Export", minisSymbol: "square.and.arrow.up")
        }
        Button {
            actions.send(.editTitle(key.sid))
        } label: {
            Label("Edit Title & Category", minisSymbol: "square.and.pencil")
        }
        Button {
            actions.send(.regenerateTitle(key.sid))
        } label: {
            Label("Regenerate Title", minisSymbol: "arrow.triangle.2.circlepath")
        }
        if BiometricAuth.isAvailable {
            if SessionLockStore.shared.isLocked(key.sid) {
                Button {
                    actions.send(.unlockSession(key.sid))
                } label: {
                    Label("Remove \(BiometricAuth.biometryDisplayName) Lock", minisSymbol: "lock.open")
                }
            } else if SessionLockStore.shared.globalEnabled {
                Button {
                    actions.send(.lockSession(key.sid))
                } label: {
                    Label(ContentView.lockWithBiometryLabel(), minisSymbol: "lock.fill")
                }
            }
        }
        Button {
            actions.send(.duplicate(key.sid))
        } label: {
            Label("Duplicate", minisSymbol: "doc.on.doc")
        }
        // Single Button that opens the shared folder-picker sheet. Deliberately
        // NOT an inline submenu of folder names: this menu body is the
        // [T-ios-contextmenu-localized-mainthread-hang] site, and listing N
        // folders here would multiply every AttributeGraph recompute by N.
        // A static Label keeps the body cost constant, and keeps folder data
        // out of the menu entirely ([T-ios-crash-contextmenu-uaf]).
        Button {
            actions.send(.moveToFolder(key.sid))
        } label: {
            // Wording follows membership: a session already in a group is being
            // MOVED BETWEEN groups, not filed for the first time. Same idiom as
            // Pin/Unpin above — `LocalizedStringKey` so the chosen key is still
            // looked up in Localizable.xcstrings (a plain String would bypass
            // localization entirely).
            Label(LocalizedStringKey(key.filed ? "Change Group" : "Move to Group"),
                  minisSymbol: key.filed ? "folder.badge.gearshape" : "folder")
        }
        // [FEAT-261104-01] Auto-grouping filed this chat: say so, and offer
        // the one-tap way out (which also counts as the user's own move).
        if key.autoFiled {
            Button {
                actions.send(.removeFromFolder(key.sid))
            } label: {
                Label {
                    Text("Remove from Group")
                    Text("Added by Auto-Grouping")
                } icon: {
                    Image(minisSymbol: "folder.badge.minus")
                }
            }
        }
        if iCloudSyncVisible {
            Button {
                actions.send(.forceSync(key.sid))
            } label: {
                Label("Force iCloud Sync", minisSymbol: "icloud.and.arrow.up")
            }
            Button {
                actions.send(.forcePull(key.sid))
            } label: {
                Label("Force Pull Messages", minisSymbol: "icloud.and.arrow.down")
            }
        }
        Button {
            actions.send(.select(key.sid))
        } label: {
            Label("Select", minisSymbol: "checkmark.circle")
        }
        Button {
            let title = (key.title ?? "Untitled").prefix(60)
            let subject = "Content Report: \(title)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let msgBody = "Session: \(key.sid)\n\nPlease describe the issue:\n".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let url = URL(string: "mailto:dev@openminis.app?subject=\(subject)&body=\(msgBody)") {
                UIApplication.shared.open(url)
            }
        } label: {
            Label("Report Content", minisSymbol: "exclamationmark.bubble")
        }
        Button(role: .destructive) {
            actions.send(.delete(key.sid))
        } label: {
            Label("Delete", minisSymbol: "trash")
        }
    }

    private var iCloudSyncVisible: Bool {
        Self.isICloudSyncVisible
    }

    private static var isICloudSyncVisible: Bool {
        if #available(iOS 17.0, *) {
            return UserDefaults.standard.bool(forKey: "cloudSync.v2.enabled")
        }
        return false
    }

    /// Builds the equivalent `LiquidGlassPopoverMenu` sections for iOS 16–25
    /// when legacy Liquid Glass is enabled.
    @MainActor
    static func liquidGlassSections(
        key: MenuKey,
        actions: SessionMenuActionChannel
    ) -> [LiquidGlassMenuSection] {
        var primary: [LiquidGlassMenuItem] = [
            LiquidGlassMenuItem(
                title: AppLocalized(key.unread ? "Mark as Read" : "Mark as Unread"),
                systemImage: key.unread ? "envelope.open" : "envelope.badge",
                action: { actions.send(key.unread ? .markRead(key.sid) : .markUnread(key.sid)) }
            ),
            LiquidGlassMenuItem(
                title: AppLocalized(key.pinned ? "Unpin" : "Pin"),
                systemImage: key.pinned ? "pin.slash" : "pin",
                action: { actions.send(.togglePin(key.sid)) }
            ),
            LiquidGlassMenuItem(
                title: AppLocalized("Export"),
                systemImage: "square.and.arrow.up",
                children: [
                    LiquidGlassMenuItem(
                        title: "JSON",
                        systemImage: "doc.text",
                        action: { actions.send(.exportJSON(key.sid)) }
                    ),
                    LiquidGlassMenuItem(
                        title: AppLocalized("Plain Text"),
                        systemImage: "text.alignleft",
                        action: { actions.send(.exportText(key.sid)) }
                    )
                ]
            ),
            LiquidGlassMenuItem(
                title: AppLocalized("Edit Title & Category"),
                systemImage: "square.and.pencil",
                action: { actions.send(.editTitle(key.sid)) }
            ),
            LiquidGlassMenuItem(
                title: AppLocalized("Regenerate Title"),
                systemImage: "arrow.triangle.2.circlepath",
                action: { actions.send(.regenerateTitle(key.sid)) }
            )
        ]

        if BiometricAuth.isAvailable {
            if SessionLockStore.shared.isLocked(key.sid) {
                primary.append(LiquidGlassMenuItem(
                    title: String(localized: "Remove \(BiometricAuth.biometryDisplayName) Lock"),
                    systemImage: "lock.open",
                    action: { actions.send(.unlockSession(key.sid)) }
                ))
            } else if SessionLockStore.shared.globalEnabled {
                primary.append(LiquidGlassMenuItem(
                    title: ContentView.lockWithBiometryLabel(),
                    systemImage: "lock.fill",
                    action: { actions.send(.lockSession(key.sid)) }
                ))
            }
        }

        primary.append(LiquidGlassMenuItem(
            title: AppLocalized("Duplicate"),
            systemImage: "doc.on.doc",
            action: { actions.send(.duplicate(key.sid)) }
        ))
        primary.append(LiquidGlassMenuItem(
            title: AppLocalized(key.filed ? "Change Group" : "Move to Group"),
            systemImage: key.filed ? "folder.badge.gearshape" : "folder",
            action: { actions.send(.moveToFolder(key.sid)) }
        ))

        if key.autoFiled {
            primary.append(LiquidGlassMenuItem(
                title: AppLocalized("Remove from Group"), systemImage: "folder.badge.minus",
                action: { actions.send(.removeFromFolder(key.sid)) }
            ))
        }
        if isICloudSyncVisible {
            primary.append(LiquidGlassMenuItem(
                title: AppLocalized("Force iCloud Sync"),
                systemImage: "icloud.and.arrow.up",
                action: { actions.send(.forceSync(key.sid)) }
            ))
            primary.append(LiquidGlassMenuItem(
                title: AppLocalized("Force Pull Messages"),
                systemImage: "icloud.and.arrow.down",
                action: { actions.send(.forcePull(key.sid)) }
            ))
        }

        primary.append(LiquidGlassMenuItem(
            title: AppLocalized("Select"),
            systemImage: "checkmark.circle",
            action: { actions.send(.select(key.sid)) }
        ))
        primary.append(LiquidGlassMenuItem(
            title: AppLocalized("Report Content"),
            systemImage: "exclamationmark.bubble",
            action: {
                let title = (key.title ?? "Untitled").prefix(60)
                let subject = "Content Report: \(title)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                let msgBody = "Session: \(key.sid)\n\nPlease describe the issue:\n".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                if let url = URL(string: "mailto:dev@openminis.app?subject=\(subject)&body=\(msgBody)") {
                    UIApplication.shared.open(url)
                }
            }
        ))

        let destructive: [LiquidGlassMenuItem] = [
            LiquidGlassMenuItem(
                title: AppLocalized("Delete"),
                systemImage: "trash",
                isDestructive: true,
                action: { actions.send(.delete(key.sid)) }
            )
        ]

        return [
            LiquidGlassMenuSection(items: primary),
            LiquidGlassMenuSection(items: destructive)
        ]
    }
}

/// Value key for the sidebar session context menu — only these fields change what
/// the menu renders (Pin/Unpin label, title in Report/Delete). A change here is
/// the only reason to rebuild the menu tree.
struct MenuKey: Equatable {
    let sid: String
    let pinned: Bool
    let title: String?
    /// Whether the session currently belongs to a group. Drives the
    /// "Move to Group" / "Change Group" wording.
    ///
    /// Carried in the KEY rather than read from a store inside `body`: the menu
    /// is `.equatable()` precisely so `body` is skipped while the key is
    /// unchanged, so a value the label depends on must participate in equality
    /// or the wording would go stale after a move. It is also a plain `Bool`,
    /// keeping this a pure value type — see the type comment above about the
    /// use-after-free that closures/reference captures caused here.
    let filed: Bool
    /// [FEAT-261024-04] The chat is unread: Mark as Read, else Mark as Unread.
    var unread: Bool = false
    /// [FEAT-261104-01] Filed by auto-grouping: the hint + Remove from Group.
    var autoFiled: Bool = false
}
