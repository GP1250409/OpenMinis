//
//  MinisIcons.swift
//  MinisMod
//
//  Unified semantic icon resolver backed by Tabler Icons (MIT, stroke-width 1.5px / 300)
//  compiled as native Custom SF Symbols (.symbolset) in TablerIcons.xcassets, with
//  graceful fallback to Apple SF Symbols when unmapped or switched to System mode.
//

import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum MinisIconStyle: String, CaseIterable, Identifiable {
    case tabler = "tabler"
    case system = "system"

    var id: String { rawValue }
}

enum MinisIcons {
    static let defaultsKey = "minisIconStyle"
    static let appGroupSuite = "group.com.minismod"
    static let didChangeNotification = Notification.Name("MinisIconStyleDidChange")

    private final class BundleToken {}
    static let resourceBundle: Bundle = Bundle(for: BundleToken.self)

    /// Verifies once per process whether `TablerIcons.xcassets` is compiled into
    /// `resourceBundle` (true in the shipping app & widget; false in standalone
    /// `swiftc` simulator regression harnesses that skip `actool`). Prevents
    /// `Image(_:bundle:)` from rendering blank views in assetless harnesses by
    /// falling back automatically to Apple SF Symbols.
    static let hasBundledTablerAssets: Bool = {
        #if canImport(UIKit)
        return UIImage(named: "tb.check", in: resourceBundle, compatibleWith: nil) != nil
        #elseif canImport(AppKit)
        return resourceBundle.image(forResource: "tb.check") != nil
        #else
        return false
        #endif
    }()

    /// Current user-selected icon style. Defaults to `.tabler` (minimalist 1.5px Tabler Icons).
    static var currentStyle: MinisIconStyle {
        if let raw = UserDefaults.standard.string(forKey: defaultsKey),
           let parsed = MinisIconStyle(rawValue: raw) {
            return parsed
        }
        if let shared = UserDefaults(suiteName: appGroupSuite)?.string(forKey: defaultsKey),
           let parsed = MinisIconStyle(rawValue: shared) {
            return parsed
        }
        return .tabler
    }

    static var useTabler: Bool {
        currentStyle == .tabler
    }

    static func setStyle(_ style: MinisIconStyle) {
        UserDefaults.standard.set(style.rawValue, forKey: defaultsKey)
        UserDefaults(suiteName: appGroupSuite)?.set(style.rawValue, forKey: defaultsKey)
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }

    /// Maps an SF Symbol name to its bundled Tabler Custom SF Symbol asset name,
    /// or `nil` when system mode is active, assets are absent, or unmapped.
    static func resolvedAssetName(for systemName: String) -> String? {
        guard useTabler, hasBundledTablerAssets else { return nil }
        return sfToTabler[systemName]
    }

    /// Maps legacy custom bitmap asset names (`ThinkingIcon`, `TerminalCircle`)
    /// to their hand-crafted Tabler-1.5px vector Custom SF Symbol counterparts.
    static func resolvedAssetName(forAsset assetName: String) -> String? {
        guard useTabler, hasBundledTablerAssets else { return nil }
        return customAssetToTabler[assetName]
    }

    private static let customAssetToTabler: [String: String] = [
        "ThinkingIcon": "tb.custom-thinking-bulb",
        "TerminalCircle": "tb.custom-terminal-circle",
    ]

    /// Complete semantic mapping from SF Symbol names to bundled Tabler 300 (.symbolset) names.
    static let sfToTabler: [String: String] = [
        "alarm": "tb.alarm",
        "ant": "tb.bug",
        "antenna.radiowaves.left.and.right": "tb.broadcast",
        "archivebox": "tb.archive",
        "archivebox.fill": "tb.archive-filled",
        "arrow.branch": "tb.git-branch",
        "arrow.clockwise": "tb.refresh",
        "arrow.clockwise.circle": "tb.refresh-dot",
        "arrow.counterclockwise": "tb.rotate",
        "arrow.down": "tb.arrow-down",
        "arrow.down.circle": "tb.circle-arrow-down",
        "arrow.down.circle.fill": "tb.circle-arrow-down-filled",
        "arrow.down.doc": "tb.file-download",
        "arrow.down.doc.fill": "tb.file-download-filled",
        "arrow.down.right.and.arrow.up.left": "tb.arrows-minimize",
        "arrow.down.to.line": "tb.download",
        "arrow.down.to.line.compact": "tb.arrow-bar-to-down",
        "arrow.left": "tb.arrow-left",
        "arrow.left.and.right": "tb.arrows-horizontal",
        "arrow.left.circle": "tb.circle-arrow-left",
        "arrow.left.to.line": "tb.arrow-bar-to-left",
        "arrow.right": "tb.arrow-right",
        "arrow.right.circle": "tb.circle-arrow-right",
        "arrow.right.to.line": "tb.arrow-bar-to-right",
        "arrow.triangle.2.circlepath": "tb.refresh",
        "arrow.triangle.2.circlepath.circle.fill": "tb.refresh",
        "arrow.triangle.2.circlepath.icloud": "tb.cloud-computing",
        "arrow.triangle.branch": "tb.git-branch",
        "arrow.triangle.merge": "tb.git-merge",
        "arrow.triangle.turn.up.right.diamond": "tb.directions",
        "arrow.trianglehead.2.counterclockwise": "tb.rotate",
        "arrow.turn.down.left": "tb.corner-down-left",
        "arrow.turn.right.down": "tb.corner-right-down",
        "arrow.up": "tb.arrow-up",
        "arrow.up.arrow.down": "tb.arrows-sort",
        "arrow.up.arrow.down.circle": "tb.arrows-transfer-up-down",
        "arrow.up.circle": "tb.circle-arrow-up",
        "arrow.up.circle.fill": "tb.circle-arrow-up-filled",
        "arrow.up.doc": "tb.file-upload",
        "arrow.up.left": "tb.arrow-up-left",
        "arrow.up.left.and.arrow.down.right": "tb.arrows-maximize",
        "arrow.up.message": "tb.message-up",
        "arrow.up.right": "tb.arrow-up-right",
        "arrow.up.right.circle": "tb.circle-arrow-up-right",
        "arrow.up.right.square": "tb.external-link",
        "arrow.up.to.line": "tb.upload",
        "arrow.uturn.backward": "tb.arrow-back-up",
        "arrow.uturn.backward.circle.fill": "tb.circle-arrow-left-filled",
        "aspectratio": "tb.aspect-ratio",
        "backward.end.fill": "tb.player-skip-back-filled",
        "banknote.fill": "tb.cash-banknote-filled",
        "bell": "tb.bell",
        "bell.fill": "tb.bell-filled",
        "bolt": "tb.bolt",
        "bolt.badge.checkmark": "tb.bolt",
        "bolt.circle": "tb.bolt",
        "bolt.fill": "tb.bolt-filled",
        "bolt.horizontal.circle": "tb.bolt",
        "bolt.horizontal.fill": "tb.bolt-filled",
        "book.closed": "tb.book-2",
        "book.closed.fill": "tb.book-filled",
        "brain": "tb.brain",
        "brain.head.profile": "tb.brain",
        "bubble.left": "tb.message-circle",
        "bubble.left.and.bubble.right": "tb.messages",
        "bubble.left.and.bubble.right.fill": "tb.messages",
        "bubble.left.and.text.bubble.right": "tb.messages",
        "bubble.left.fill": "tb.message-circle-filled",
        "calendar": "tb.calendar",
        "calendar.badge.clock": "tb.calendar-clock",
        "calendar.badge.minus": "tb.calendar-minus",
        "camera": "tb.camera",
        "character.bubble": "tb.message-language",
        "chart.line.uptrend.xyaxis": "tb.chart-line",
        "chart.pie.fill": "tb.chart-pie-filled",
        "checkmark": "tb.check",
        "checkmark.circle": "tb.circle-check",
        "checkmark.circle.fill": "tb.circle-check-filled",
        "checkmark.icloud.fill": "tb.cloud-check",
        "checkmark.seal.fill": "tb.rosette-discount-check-filled",
        "chevron.backward": "tb.chevron-left",
        "chevron.compact.right": "tb.chevron-compact-right",
        "chevron.down": "tb.chevron-down",
        "chevron.forward": "tb.chevron-right",
        "chevron.left": "tb.chevron-left",
        "chevron.left.forwardslash.chevron.right": "tb.code",
        "chevron.right": "tb.chevron-right",
        "chevron.up": "tb.chevron-up",
        "chevron.up.chevron.down": "tb.selector",
        "circle": "tb.circle",
        "circle.dashed": "tb.circle-dashed",
        "circle.fill": "tb.circle-filled",
        "circle.hexagongrid": "tb.hexagons",
        "circle.slash": "tb.ban",
        "clear": "tb.backspace",
        "clock": "tb.clock",
        "clock.arrow.circlepath": "tb.history",
        "clock.badge.exclamationmark": "tb.clock-exclamation",
        "control": "tb.chevron-up",
        "cpu": "tb.cpu",
        "cpu.fill": "tb.cpu-2",
        "curlybraces": "tb.braces",
        "cylinder": "tb.database",
        "cylinder.split.1x2": "tb.database",
        "delete.left.fill": "tb.backspace-filled",
        "desktopcomputer": "tb.device-desktop",
        "diamond": "tb.diamond",
        "doc": "tb.file",
        "doc.badge.arrow.up": "tb.file-upload",
        "doc.badge.ellipsis": "tb.file-dots",
        "doc.badge.gearshape": "tb.file-settings",
        "doc.fill": "tb.file-filled",
        "doc.on.clipboard": "tb.clipboard-text",
        "doc.on.doc": "tb.copy",
        "doc.plaintext": "tb.file-text",
        "doc.richtext": "tb.file-description",
        "doc.richtext.fill": "tb.file-description-filled",
        "doc.text": "tb.file-text",
        "doc.text.fill": "tb.file-text-filled",
        "doc.zipper": "tb.file-zip",
        "document.on.clipboard": "tb.clipboard-text",
        "dot.radiowaves.left.and.right": "tb.broadcast",
        "eject": "tb.player-eject",
        "ellipsis": "tb.dots",
        "ellipsis.bubble": "tb.message-dots",
        "ellipsis.circle": "tb.dots-circle-horizontal",
        "envelope.badge": "tb.mail-exclamation",
        "envelope.open": "tb.mail-opened",
        "escape": "tb.square-letter-x",
        "exclamationmark.arrow.triangle.2.circlepath": "tb.refresh-alert",
        "exclamationmark.bubble": "tb.message-report",
        "exclamationmark.circle": "tb.alert-circle",
        "exclamationmark.circle.fill": "tb.alert-circle-filled",
        "exclamationmark.icloud": "tb.cloud-exclamation",
        "exclamationmark.octagon": "tb.alert-octagon",
        "exclamationmark.shield.fill": "tb.shield-exclamation",
        "exclamationmark.triangle": "tb.alert-triangle",
        "exclamationmark.triangle.fill": "tb.alert-triangle-filled",
        "externaldrive": "tb.server",
        "externaldrive.badge.plus": "tb.database-plus",
        "externaldrive.badge.questionmark": "tb.database-exclamation",
        "externaldrive.connected.to.line.below": "tb.database-share",
        "externaldrive.connected.to.line.below.fill": "tb.database-share",
        "externaldrive.fill": "tb.server-2",
        "eye": "tb.eye",
        "eye.slash": "tb.eye-off",
        "faceid": "tb.face-id",
        "film": "tb.movie",
        "film.fill": "tb.movie",
        "folder": "tb.folder",
        "folder.badge.gearshape": "tb.folder-cog",
        "folder.badge.minus": "tb.folder-minus",
        "folder.badge.person.crop": "tb.folder-share",
        "folder.badge.plus": "tb.folder-plus",
        "folder.badge.questionmark": "tb.folder-question",
        "folder.fill": "tb.folder-filled",
        "folder.fill.badge.person.crop": "tb.folder-share",
        "forward.end": "tb.player-skip-forward",
        "forward.end.fill": "tb.player-skip-forward-filled",
        "gear": "tb.settings",
        "gearshape": "tb.settings",
        "gearshape.fill": "tb.settings-filled",
        "globe": "tb.world",
        "globe.americas.fill": "tb.world",
        "globe.badge.chevron.backward": "tb.world-cog",
        "gobackward.10": "tb.rewind-backward-10",
        "goforward.10": "tb.rewind-forward-10",
        "hand.point.up.left": "tb.pointer",
        "hand.point.up.left.fill": "tb.pointer-filled",
        "hand.raised": "tb.hand-stop",
        "hand.raised.fill": "tb.hand-stop",
        "heart": "tb.heart",
        "heart.fill": "tb.heart-filled",
        "hourglass": "tb.hourglass",
        "icloud": "tb.cloud",
        "icloud.and.arrow.down": "tb.cloud-download",
        "icloud.and.arrow.up": "tb.cloud-upload",
        "icloud.fill": "tb.cloud-filled",
        "info": "tb.info-small",
        "info.circle": "tb.info-circle",
        "info.circle.fill": "tb.info-circle-filled",
        "iphone": "tb.device-mobile",
        "key": "tb.key",
        "key.fill": "tb.key-filled",
        "key.slash": "tb.key-off",
        "keyboard": "tb.keyboard",
        "keyboard.chevron.compact.down": "tb.keyboard-hide",
        "largecircle.fill.circle": "tb.circle-dot-filled",
        "lightbulb": "tb.bulb",
        "lightbulb.fill": "tb.bulb-filled",
        "link": "tb.link",
        "link.circle.fill": "tb.link",
        "list.bullet.circle": "tb.list",
        "list.bullet.indent": "tb.indent-increase",
        "list.bullet.rectangle": "tb.list-details",
        "location.circle.fill": "tb.location-filled",
        "lock": "tb.lock",
        "lock.fill": "tb.lock-filled",
        "lock.open": "tb.lock-open",
        "lock.open.fill": "tb.lock-open-2",
        "lock.shield": "tb.shield-lock",
        "lock.shield.fill": "tb.shield-lock-filled",
        "lock.slash": "tb.lock-off",
        "macwindow": "tb.app-window",
        "magnifyingglass": "tb.search",
        "map.fill": "tb.map-2",
        "memorychip": "tb.cpu",
        "mic": "tb.microphone",
        "mic.and.signal.meter": "tb.microphone",
        "mic.fill": "tb.microphone-filled",
        "minus": "tb.minus",
        "minus.circle": "tb.circle-minus",
        "minus.circle.fill": "tb.circle-minus-filled",
        "moon": "tb.moon",
        "moon.stars": "tb.moon-stars",
        "mountain.2": "tb.mountain",
        "music.note": "tb.music",
        "network": "tb.network",
        "nosign": "tb.ban",
        "note.text": "tb.notes",
        "number": "tb.hash",
        "number.circle.fill": "tb.calculator-filled",
        "opticid": "tb.scan-eye",
        "paintbrush": "tb.brush",
        "paintbrush.fill": "tb.brush",
        "paintbrush.pointed.fill": "tb.brush",
        "paintpalette.fill": "tb.palette-filled",
        "paperplane": "tb.send",
        "paperplane.fill": "tb.send",
        "pause.circle": "tb.player-pause",
        "pause.circle.fill": "tb.player-pause-filled",
        "pause.fill": "tb.player-pause-filled",
        "pencil": "tb.pencil",
        "pencil.line": "tb.edit",
        "percent": "tb.percentage",
        "person": "tb.user",
        "person.2": "tb.users",
        "person.2.circle.fill": "tb.users-group",
        "person.2.fill": "tb.users-group",
        "person.badge.shield.checkmark": "tb.user-shield",
        "person.crop.circle.fill": "tb.user-circle",
        "person.fill": "tb.user-filled",
        "photo": "tb.photo",
        "photo.badge.exclamationmark": "tb.photo-exclamation",
        "photo.badge.plus": "tb.photo-plus",
        "photo.fill": "tb.photo-filled",
        "photo.on.rectangle": "tb.photo",
        "pin": "tb.pin",
        "pin.fill": "tb.pin-filled",
        "pin.slash": "tb.pinned-off",
        "pip": "tb.picture-in-picture",
        "pip.enter": "tb.picture-in-picture-on",
        "pip.fill": "tb.picture-in-picture-filled",
        "play.circle": "tb.player-play",
        "play.circle.fill": "tb.circle-caret-right-filled",
        "play.fill": "tb.player-play-filled",
        "play.rectangle.fill": "tb.player-play-filled",
        "plus": "tb.plus",
        "plus.bubble": "tb.message-plus",
        "plus.circle": "tb.circle-plus",
        "plus.circle.fill": "tb.circle-plus-filled",
        "plus.rectangle.on.folder": "tb.folder-plus",
        "point.3.connected.trianglepath.dotted": "tb.topology-ring-3",
        "printer": "tb.printer",
        "puzzlepiece.extension": "tb.puzzle",
        "puzzlepiece.extension.fill": "tb.puzzle-filled",
        "questionmark.bubble": "tb.message-question",
        "questionmark.bubble.fill": "tb.help-circle-filled",
        "questionmark.circle": "tb.help-circle",
        "questionmark.folder": "tb.folder-question",
        "rectangle.3.group": "tb.components",
        "rectangle.compress.vertical": "tb.arrows-minimize",
        "rectangle.inset.topleft.filled": "tb.layout-sidebar",
        "rectangle.portrait.and.arrow.right": "tb.logout",
        "rectangle.stack.badge.plus": "tb.library-plus",
        "rectangle.stack.fill": "tb.stack-2-filled",
        "repeat": "tb.repeat",
        "return": "tb.corner-down-left",
        "safari": "tb.compass",
        "safari.fill": "tb.compass-filled",
        "scope": "tb.focus-2",
        "server.rack": "tb.server-2",
        "shield.lefthalf.filled": "tb.shield-half-filled",
        "shippingbox": "tb.package",
        "shippingbox.fill": "tb.package",
        "sidebar.left": "tb.layout-sidebar",
        "slash.circle": "tb.ban",
        "slider.horizontal.3": "tb.adjustments-horizontal",
        "sparkles": "tb.sparkles",
        "speaker.slash": "tb.volume-off",
        "speaker.slash.fill": "tb.volume-off",
        "speaker.wave.1": "tb.volume-2",
        "speaker.wave.1.fill": "tb.volume-2",
        "speaker.wave.2": "tb.volume",
        "speaker.wave.2.fill": "tb.volume",
        "speedometer": "tb.gauge",
        "square.and.arrow.down": "tb.download",
        "square.and.arrow.down.on.square": "tb.copy-plus",
        "square.and.arrow.up": "tb.share-2",
        "square.and.pencil": "tb.edit",
        "square.grid.2x2": "tb.layout-grid",
        "square.grid.2x2.fill": "tb.layout-grid-filled",
        "square.on.square": "tb.copy",
        "square.stack.3d.up": "tb.stack-2",
        "square.stack.3d.up.fill": "tb.stack-2-filled",
        "star": "tb.star",
        "star.fill": "tb.star-filled",
        "stethoscope": "tb.stethoscope",
        "stop.circle": "tb.player-stop",
        "stop.circle.fill": "tb.player-stop-filled",
        "stop.fill": "tb.player-stop-filled",
        "sun.max": "tb.sun",
        "sun.max.fill": "tb.sun-filled",
        "tablecells": "tb.table",
        "tablecells.badge.ellipsis": "tb.table-options",
        "tag.fill": "tb.tag-filled",
        "terminal": "tb.terminal-2",
        "terminal.fill": "tb.terminal-2",
        "text.alignleft": "tb.align-left",
        "text.bubble": "tb.message",
        "text.insert": "tb.text-plus",
        "text.quote": "tb.quote",
        "timer": "tb.stopwatch",
        "touchid": "tb.fingerprint",
        "trash": "tb.trash",
        "trash.fill": "tb.trash-filled",
        "trash.slash": "tb.trash-off",
        "tray.and.arrow.down": "tb.inbox",
        "tray.and.arrow.up": "tb.upload",
        "video": "tb.video",
        "video.badge.plus": "tb.video-plus",
        "waveform": "tb.waveform",
        "waveform.and.mic": "tb.microphone",
        "waveform.badge.mic": "tb.microphone",
        "wifi": "tb.wifi",
        "wifi.exclamationmark": "tb.wifi-off",
        "wifi.slash": "tb.wifi-off",
        "wrench.and.screwdriver": "tb.tools",
        "wrench.and.screwdriver.fill": "tb.tools",
        "x.circle": "tb.circle-x",
        "xmark": "tb.x",
        "xmark.bin": "tb.trash-x",
        "xmark.circle": "tb.circle-x",
        "xmark.circle.fill": "tb.circle-x-filled",
        "xmark.octagon.fill": "tb.alert-octagon-filled",
        "xmark.seal": "tb.rosette-discount-off",
    ]

    #if canImport(UIKit)
    /// Pre-sized 24pt toolbar image for the Home terminal button (`TerminalCircle`).
    /// Uses the crisp Tabler-1.5px vector `.symbolset` in Tabler mode and falls back
    /// to the original bitmap asset in System mode.
    static func terminalCircleToolbarImage(pointSize: CGFloat = 22) -> UIImage {
        if useTabler {
            let cfg = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
            if let img = UIImage(named: "tb.custom-terminal-circle", in: resourceBundle, with: cfg) {
                return img.withRenderingMode(.alwaysTemplate)
            }
        }
        let side: CGFloat = 24
        guard let source = UIImage(named: "TerminalCircle", in: resourceBundle, with: nil) else {
            return UIImage()
        }
        let size = CGSize(width: side, height: side)
        let scaled = UIGraphicsImageRenderer(size: size).image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }
        return scaled.withRenderingMode(.alwaysTemplate)
    }
    #endif
}

// MARK: - SwiftUI Drop-in Initializers

extension Image {
    /// Renders the semantic Tabler Custom SF Symbol when Tabler icon style is active,
    /// falling back automatically to Apple's `Image(systemName:)`.
    init(minisSymbol systemName: String) {
        if let asset = MinisIcons.resolvedAssetName(for: systemName) {
            self.init(asset, bundle: MinisIcons.resourceBundle)
        } else {
            self.init(systemName: systemName)
        }
    }

    /// Renders the Tabler-1.5px vector replacement for legacy custom assets
    /// (`ThinkingIcon`, `TerminalCircle`) when Tabler icon style is active.
    init(minisAsset assetName: String) {
        if let mapped = MinisIcons.resolvedAssetName(forAsset: assetName) {
            self.init(mapped, bundle: MinisIcons.resourceBundle)
        } else {
            self.init(assetName, bundle: MinisIcons.resourceBundle)
        }
    }
}

extension Label where Title == Text, Icon == Image {
    init(_ titleKey: LocalizedStringKey, minisSymbol systemName: String) {
        self.init {
            Text(titleKey)
        } icon: {
            Image(minisSymbol: systemName)
        }
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, minisSymbol systemName: String) {
        self.init {
            Text(title)
        } icon: {
            Image(minisSymbol: systemName)
        }
    }
}

// MARK: - UIKit Drop-in Helpers

#if canImport(UIKit)
extension UIImage {
    /// Loads the semantic Tabler Custom SF Symbol with full `UIImage.Configuration` support,
    /// falling back automatically to `UIImage(systemName:...)`.
    static func minisSymbol(
        _ systemName: String,
        withConfiguration configuration: UIImage.Configuration? = nil
    ) -> UIImage? {
        if let asset = MinisIcons.resolvedAssetName(for: systemName),
           let img = UIImage(named: asset, in: MinisIcons.resourceBundle, with: configuration) {
            return img
        }
        if let configuration {
            return UIImage(systemName: systemName, withConfiguration: configuration)
        }
        return UIImage(systemName: systemName)
    }

    static func minisSymbol(
        _ systemName: String,
        compatibleWith traitCollection: UITraitCollection?
    ) -> UIImage? {
        if let asset = MinisIcons.resolvedAssetName(for: systemName),
           let img = UIImage(named: asset, in: MinisIcons.resourceBundle, compatibleWith: traitCollection) {
            return img
        }
        return UIImage(systemName: systemName, compatibleWith: traitCollection)
    }
}
#endif
