import SwiftUI
import UIKit

struct FolderAppearanceFixture: View {
    let box: FloatingBarGeometryBox
    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 68)
                .modifier(FolderCardBackground(isDropTarget: false, isExpanded: false))
                .padding(.horizontal, 6)
            Color.clear.frame(height: 24)
            Color.clear.frame(height: 68)
                .modifier(FolderCardBackground(isDropTarget: false, isExpanded: true))
                .padding(.horizontal, 6)
            Color.clear.frame(height: 68)
                .background(FolderMemberRowBackground(isLast: false))
            Color.clear.frame(height: 68)
                .background(FolderMemberRowBackground(isLast: true))
        }
        .frame(width: 320)
        .background(FloatingBarGeometryMarker(box: box))
    }
}

extension AccordionTestApp {
    func rgb(_ image: UIImage, _ point: CGPoint) -> [Int] {
        guard let cg = image.cgImage,
              let crop = cg.cropping(to: CGRect(x: Int(point.x * image.scale), y: Int(point.y * image.scale), width: 1, height: 1)) else { return [0,0,0] }
        var bytes: [UInt8] = [0,0,0,0]
        bytes.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes.prefix(3).map(Int.init)
    }
    func folderAppearanceTest() {
        let box = FloatingBarGeometryBox()
        let host = UIHostingController(rootView: FolderAppearanceFixture(box: box))
        window!.rootViewController = host
        var lones: [(UIUserInterfaceStyle, [Int])] = []
        for style in [UIUserInterfaceStyle.light, .dark] {
            host.overrideUserInterfaceStyle = style
            host.view.backgroundColor = .systemBackground
            host.view.layoutIfNeeded(); pump(0.3)
            guard let marker = box.marker else { check(false, "folder fixture mounted"); return }
            let rect = marker.convert(marker.bounds, to: host.view)
            let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
                host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            let title = rgb(image, CGPoint(x: rect.midX, y: rect.minY + 126))
            let member = rgb(image, CGPoint(x: rect.midX, y: rect.minY + 194))
            print("FOLDER_COLORS style=\(style.rawValue) title=\(title) member=\(member)")
            check(zip(title, member).allSatisfy { abs($0 - $1) <= 2 }, "expanded menu shares member background without extra tint")
            let divider = rgb(image, CGPoint(x: rect.midX, y: rect.minY + 160 - 0.25))
            check(zip(divider, title).contains { abs($0 - $1) >= 3 }, "only header-to-member boundary has a visible fine rule")
            let scale = image.scale
            func edgeStrength(_ y: CGFloat) -> Int {
                let base = rgb(image, CGPoint(x: rect.midX, y: rect.minY + y))
                return (-2...8).reduce(0) { sum, step in
                    let color = rgb(image, CGPoint(x: rect.minX + 6 + CGFloat(step)/scale, y: rect.minY + y))
                    return sum + zip(color, base).reduce(0) { $0 + abs($1.0 - $1.1) }
                }
            }
            let collapsed = edgeStrength(34), expanded = edgeStrength(194)
            print("FOLDER_EDGE style=\(style.rawValue) collapsed=\(collapsed) expanded=\(expanded)")
            // Upstream uses the same 0.75pt highlight on expanded segments;
            // a stronger-than-collapsed edge is no longer the requested style.
            check(expanded > 0, "upstream-style expanded outer edge remains visible")
            let filename = style == .light ? "folder-light.png" : "folder-dark.png"
            try? image.pngData()?.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(filename))
            lones.append((style, rgb(image, CGPoint(x: rect.midX, y: rect.minY + 34))))
        }
        // After the loop: the preview test replaces the window's root.
        for (style, lone) in lones { memberPreviewTest(style: style, loneCard: lone) }
        headerPreviewMaskTest()
        compactSidebarGeometryTest()
        folderCollapseCornersCleanTest()
    }

    func compactSidebarGeometryTest() {
        let m = CompactSidebarRowMetrics.self
        UserDefaults.standard.removeObject(forKey: LiquidGlassChromeSizeSettings.defaultsKey)
        UserDefaults.standard.removeObject(forKey: LiquidGlassChromeSizeSettings.iconDefaultsKey)
        defer {
            UserDefaults.standard.removeObject(forKey: LiquidGlassChromeSizeSettings.defaultsKey)
            UserDefaults.standard.removeObject(forKey: LiquidGlassChromeSizeSettings.iconDefaultsKey)
        }

        // Default Standard (44pt) mode
        check(LiquidGlassChromeSizeSettings.controlDiameter == 44 && LiquidGlassChromeSizeSettings.iconDiameter == 44,
              "default mode keeps both capsules and icons at 44pt")
        check(m.icon == 44 && m.folderCardHeight == 52 && m.folderHeaderHeight + m.folderFooterGap == 62,
              "default 44pt standard folder keeps a 52pt card plus 10pt separation")
        check(m.folderMemberHeight(title: 19, subtitle: 16.5) == 60 && m.folderMemberSpacing == 4,
              "standard folder member height stays 60pt with a separate 4pt spacing slot")
        check(m.folderSideInset + m.folderContentInset == 16 && m.folderContentInset == 4 && m.folderCardCornerRadius == 16,
              "default 44pt folder keeps icon x at 16pt with equal 12pt outer gutters and concentric 16pt corners")
        check(m.sessionHeight(title: 19, subtitle: 16.5) == 52 && m.sessionHeight(title: 30.5, subtitle: 24) == 67,
              "default 44pt session preserves its 44pt icon and grows for larger text")

        // Mixed mode: 44pt capsules + 40pt icons
        UserDefaults.standard.set(false, forKey: LiquidGlassChromeSizeSettings.defaultsKey)
        UserDefaults.standard.set(true, forKey: LiquidGlassChromeSizeSettings.iconDefaultsKey)
        check(LiquidGlassChromeSizeSettings.controlDiameter == 44 && LiquidGlassChromeSizeSettings.iconDiameter == 40,
              "independent icon setting supports 44pt capsules with 40pt icons")
        check(m.icon == 40 && m.folderCardHeight == 48 && m.folderCardCornerRadius == 15,
              "44pt capsule + 40pt icon mode scales list icons and concentric folder corners to 40pt/15pt")

        // Compact (40pt) mode (with explicit icon key cleared, falls back to capsule key)
        UserDefaults.standard.removeObject(forKey: LiquidGlassChromeSizeSettings.iconDefaultsKey)
        UserDefaults.standard.set(true, forKey: LiquidGlassChromeSizeSettings.defaultsKey)
        check(m.icon == 40 && m.folderCardHeight == 48 && m.folderHeaderHeight + m.folderFooterGap == 58,
              "compact folder keeps a 48pt card plus 10pt separation")
        check(m.folderSideInset + m.folderContentInset == 16 && m.folderContentInset == 4 && m.folderCardCornerRadius == 15,
              "compact folder keeps icon x at 16pt with equal 12pt outer gutters and concentric 15pt corners")
        check(m.sessionHeight(title: 19, subtitle: 16.5) == 48 && m.sessionHeight(title: 30.5, subtitle: 24) == 67,
              "compact session preserves its 40pt icon and grows for larger text")
        let rowHeight = m.sessionHeight(title: 19, subtitle: 16.5)
        let sessions = AccordionSectionGeometry(id: "sessions", folderID: nil, count: 3, rowHeight: rowHeight,
                                                labelHeight: 0, headerHeight: 0, footerHeight: 0,
                                                rowSpacing: m.sessionRowSpacing)
        let layout = AccordionCollectionLayout()
        let collection = UICollectionView(frame: CGRect(x: 0, y: 0, width: 390, height: 400), collectionViewLayout: layout)
        layout.sections = [sessions]
        layout.reveal = [1]
        layout.prepare()
        let rows = (0..<3).compactMap { layout.layoutAttributesForItem(at: IndexPath(item: $0, section: 0))?.frame }
        check(collection.collectionViewLayout === layout && rows.map(\.minY) == [0, 60, 120]
              && rows.allSatisfy { $0.height == 48 }, "48pt session frames have 12pt between them")
        check(sessions.fullHeight == 168 && sessions.rowStride - m.icon == 20,
              "loose session avatars have 20pt clearance, with no trailing row spacing")
        let folderRowHeight = m.folderMemberHeight(title: 19, subtitle: 16.5)
        let folder = AccordionSectionGeometry(id: "folder", folderID: "folder", count: 2, rowHeight: folderRowHeight,
                                              labelHeight: 0, headerHeight: m.folderHeaderHeight,
                                              footerHeight: m.folderFooterGap, rowSpacing: m.folderMemberSpacing,
                                              cardSideInset: m.folderSideInset, cardTopInset: m.folderOuterGap,
                                              lastMemberBottomInset: 0)
        check(folderRowHeight == 56 && folder.rowStride - m.icon == 20 && folder.rowStride == sessions.rowStride,
              "expanded members keep 56pt rows and have 20pt between avatars")
        check(folder.visibleMemberHeight(row: 0, reveal: 1) == 60
              && folder.visibleMemberHeight(row: 1, reveal: 1) == 56
              && folder.fullHeight == 116 && folder.visibleMemberHeight(row: 0, reveal: 0.5) == 58,
              "card fill covers only the inter-row strip, including during a reveal")
        check(folder.liveCardRect(width: 390, headerY: 20, reveal: 0) == CGRect(x: 12, y: 24, width: 366, height: 48)
              && folder.liveCardRect(width: 390, headerY: 20, reveal: 1) == CGRect(x: 12, y: 24, width: 366, height: 164),
              "compact animation rect matches the outer border at both ends")
        let rect = CGRect(x: 0, y: 0, width: 390, height: 56)
        let lifted = FolderLiftPreviewShape(compactSidebar: true).path(in: rect).boundingRect
        check(lifted == rect.insetBy(dx: 12, dy: 4), "compact member lift matches folder card height and 12pt sides")
        let looseRect = CGRect(x: 0, y: 0, width: 390, height: 48)
        let looseLifted = FolderLiftPreviewShape(compactSidebar: true, verticalInset: 0).path(in: looseRect).boundingRect
        check(looseLifted == CGRect(x: 12, y: 0, width: 366, height: 48)
              && looseLifted.size == lifted.size && looseLifted.minX == lifted.minX,
              "compact ungrouped session lift matches grouped member card width, height and 12pt sides")
        let header = FolderCardPreviewShape(expanded: false, compactSidebar: true).path(in: rect).boundingRect
        check(header == rect.insetBy(dx: 8, dy: 0), "compact header lift keeps a symmetric 4pt band outside the card")
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let card = UIColor(white: style == .dark ? 0.18 : 0.88, alpha: 1)
            let weak = card.withAlphaComponent(0.15)
            let strong: UIColor = style == .dark ? .white : .black
            let floor = SidebarFolderPalette.outerEdge(weak, card: card, page: card).resolvedColor(with: traits)
            check(!floor.isEqual(weak), "custom outer edge strengthens when it blends into the card")
            check(SidebarFolderPalette.outerEdge(strong, card: card, page: card).resolvedColor(with: traits).isEqual(strong),
                  "a legible outer edge keeps the theme color")
            check(SidebarFolderPalette.iconEdge(weak, plate: card, card: card, page: card, traits: traits).cgColor.alpha > 0,
                  "low-contrast custom icon plate gets an outline")
            check(SidebarFolderPalette.iconEdge(weak, plate: strong, card: card, page: card, traits: traits).cgColor.alpha == 0,
                  "a clearly separated icon plate does not get an added outline")
            let standard = render(FolderComposedIcon(glyphs: []).background(Color.white), w: 40, h: 40, style: style)
            let darkened = render(FolderComposedIcon(glyphs: [], darkerBackground: true).background(Color.white), w: 40, h: 40, style: style)
            let point = CGPoint(x: 7, y: 20)
            check(rgb(darkened, point).reduce(0, +) < rgb(standard, point).reduce(0, +),
                  "compact icon plate is darker than the standard plate")
        }
    }

    /// Folder member long-press preview. Two things are asserted:
    ///
    /// 1. The platter's mask (FolderLiftPreviewShape) is exactly the lone card
    ///    FolderLiftedCard draws — 6pt sides, 4pt top/bottom, radius 16 — so
    ///    the lift keeps the accepted uniform 4pt gap and card colour.
    /// 2. The row keeps its welded segment UNDER that card while it is held
    ///    (production: ZStack of FolderMemberRowBackground + FolderLiftedCard).
    ///    The old pressed branch replaced the segment, leaving a hole in the
    ///    group around the platter; on cancel the returning platter crossed it
    ///    and read as a stray rounded card (video_B6D9D356.mp4, 3.4-4.0 s).
    func memberPreviewTest(style: UIUserInterfaceStyle, loneCard: [Int]) {
        let w: CGFloat = 398, h: CGFloat = 76
        let mask = FolderLiftPreviewShape()
        let path = mask.path(in: CGRect(x: 0, y: 0, width: w, height: h))
        let bounds = path.boundingRect
        print("MEMBER_PREVIEW_MASK \(bounds.minX),\(bounds.minY),\(bounds.width),\(bounds.height)")
        check(abs(bounds.minX - 6) < 0.5 && abs(bounds.maxX - (w - 6)) < 0.5
              && abs(bounds.minY - 4) < 0.5 && abs(bounds.maxY - (h - 4)) < 0.5,
              "member preview mask is the lone card: 6pt sides, 4pt top/bottom")
        check(!path.contains(CGPoint(x: 6.5, y: 4.5)), "member preview mask rounds its corners")

        // What UIKit snapshots as the platter while the menu holds the row.
        // Production: the source holds only the lifted card; the welded
        // segment is painted outside the menu source.
        let platter = render(Color.clear.frame(width: w, height: h).background {
            FolderLiftedCard(bottomInset: 4)
        }.clipShape(FolderLiftPreviewShape()), w: w, h: h, style: style)
        // The same row once the menu is gone.
        let settled = render(Color.clear.frame(width: w, height: h)
            .background(FolderMemberRowBackground(isLast: false)), w: w, h: h, style: style)

        // 1. Platter keeps the equal-gap card look.
        check([CGPoint(x: w/2, y: 2), CGPoint(x: w/2, y: h - 2)].allSatisfy { alpha(platter, $0) == 0 },
              "lifted member leaves a clear 4pt top and bottom gap")
        check([CGPoint(x: 2, y: h/2), CGPoint(x: w - 2, y: h/2)].allSatisfy { alpha(platter, $0) == 0 },
              "lifted member is inset 6pt from the row sides")
        check([CGPoint(x: w/2, y: 6), CGPoint(x: w/2, y: h - 6), CGPoint(x: 8, y: h/2), CGPoint(x: w - 8, y: h/2)]
              .allSatisfy { alpha(platter, $0) == 255 }, "lifted card surface starts at the inset")
        let card = rgb(platter, CGPoint(x: w - 30, y: h - 8))
        print("MEMBER_PREVIEW_COLOR style=\(style.rawValue) card=\(card) lone=\(loneCard)")
        check(zip(card, loneCard).allSatisfy { abs($0 - $1) <= 2 }, "lifted card uses the folder card colour, no pressed tint")

        // 2. The group is NOT carved: behind the card's 4pt bands the welded
        //    segment is still painted, so a cancelled menu lands on a
        //    continuous group instead of a hole with a card over it.
        let held = render(Color.clear.frame(width: w, height: h).background {
            ZStack {
                FolderMemberRowBackground(isLast: false)
                FolderLiftedCard(bottomInset: 4)
            }
        }, w: w, h: h, style: style)
        // Compared against the settled row rather than a fixed alpha: the
        // welded segment is a material on iOS 26, so its own alpha is not 255
        // over a clear backdrop — what matters is that the surface the platter
        // hides (its 4pt bands) is the SAME one the dismissal lands on.
        let gapPoints = [CGPoint(x: w/2, y: 2), CGPoint(x: w/2, y: h - 2), CGPoint(x: 8, y: 2)]
        check(gapPoints.allSatisfy { p in
                zip(rgb(held, p), rgb(settled, p)).allSatisfy { abs($0 - $1) <= 2 }
              },
              "held row keeps the group surface in the card's gaps")
        // (Colour parity with the SETTLED row is deliberately not sampled
        // here: on iOS 26 a member segment is a material, which renders empty
        // when drawn over a clear backdrop. The platter's solid card is the
        // documented parity constant — FolderSurface.sampledGlassColor — and
        // the appearance parity is covered by FOLDER_COLORS above.)
        let filename = style == .light ? "folder-preview-light.png" : "folder-preview-dark.png"
        try? platter.pngData()?.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(filename))
    }

    func render<V: View>(_ view: V, w: CGFloat, h: CGFloat, style: UIUserInterfaceStyle) -> UIImage {
        let host = UIHostingController(rootView: view)
        host.overrideUserInterfaceStyle = style
        host.view.backgroundColor = .clear
        let root = UIViewController(); root.view.backgroundColor = .clear
        window!.rootViewController = root
        root.addChild(host); root.view.addSubview(host.view); host.didMove(toParent: root)
        host.view.frame = CGRect(origin: CGPoint(x: 0, y: 100), size: CGSize(width: w, height: h))
        host.view.layoutIfNeeded(); pump(0.3)
        return snapshot(host.view)
    }

    func snapshot(_ view: UIView) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.opaque = false
        return UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
        }
    }

    func alpha(_ image: UIImage, _ point: CGPoint) -> Int {
        guard let cg = image.cgImage,
              let crop = cg.cropping(to: CGRect(x: Int(point.x * image.scale), y: Int(point.y * image.scale), width: 1, height: 1)) else { return -1 }
        var bytes: [UInt8] = [0,0,0,0]
        bytes.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return Int(bytes[3])
    }

    /// Folder header preview: expanded and collapsed share ONE mask (4pt band
    /// on all four sides, radius 20). An expanded header's menu source holds
    /// only its card body (FolderCardFill, 4pt short of the row bottom, all
    /// corners rounded); its welded segment is painted outside the source.
    func headerPreviewMaskTest() {
        let w: CGFloat = 390, h: CGFloat = 68
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let expanded = FolderCardPreviewShape(expanded: true).path(in: rect)
        let e = expanded.boundingRect
        print("HEADER_PREVIEW_MASK expanded=\(e.minX),\(e.minY),\(e.width),\(e.height)")
        check(abs(e.minX - 2) < 0.5 && abs(e.maxX - 388) < 0.5 && abs(e.minY) < 0.5 && abs(e.maxY - 68) < 0.5,
              "expanded header preview mask = collapsed mask (4pt band on every side)")
        check(FolderCardPreviewShape(expanded: false).path(in: rect).boundingRect == e,
              "expanded and collapsed header masks are identical")
        for style in [UIUserInterfaceStyle.light, .dark] {
            // What the platter shows: only the source (card body), masked.
            let platter = render(Color.clear.frame(width: w, height: h).background {
                FolderCardFill().padding(.bottom, FolderCardPreviewShape.gap)
                    .padding(.horizontal, 6).padding(.top, 4)
            }.clipShape(FolderCardPreviewShape(expanded: true)), w: w, h: h, style: style)
            let bands = [CGPoint(x: w/2, y: 2), CGPoint(x: w/2, y: h - 2), CGPoint(x: 4, y: h/2), CGPoint(x: w - 4, y: h/2)]
            print("HEADER_PLATTER_BANDS style=\(style.rawValue) \(bands.map { alpha(platter, $0) })")
            check(bands.allSatisfy { alpha(platter, $0) == 0 }, "expanded header platter keeps a 4pt band on all four sides")
            check([CGPoint(x: w/2, y: 6), CGPoint(x: w/2, y: h - 6), CGPoint(x: 8, y: h/2), CGPoint(x: w - 8, y: h/2)]
                  .allSatisfy { alpha(platter, $0) > 0 }, "expanded header platter card reaches its inset on all sides")
            check(alpha(platter, CGPoint(x: 7, y: h - 5)) == 0, "expanded header platter card has rounded bottom corners")
            // What the list shows: segment strip (outside the source) + body.
            let list = render(Color.clear.frame(width: w, height: h).background {
                FolderCardFill().padding(.bottom, FolderCardPreviewShape.gap)
                    .padding(.horizontal, 6).padding(.top, 4)
            }.background {
                Color.clear.modifier(FolderCardBackground(isDropTarget: false, isExpanded: true))
                    .mask { FolderWeldStrip(bottomGap: FolderCardPreviewShape.gap).fill(style: FillStyle(eoFill: true)) }
                    .padding(.horizontal, 6).padding(.top, 4)
            }, w: w, h: h, style: style)
            let mid = rgb(list, CGPoint(x: w/2, y: 30)), weld = rgb(list, CGPoint(x: w/2, y: h - 1.5))
            let corner = rgb(list, CGPoint(x: 8, y: h - 2))
            print("HEADER_LIST_WELD style=\(style.rawValue) body=\(mid) weld=\(weld) corner=\(corner) a=\(alpha(list, CGPoint(x: 8, y: h - 2)))")
            // A material segment (iOS 26) renders empty over the clear test
            // backdrop, so the weld paint is asserted on opaque systems only.
            if #unavailable(iOS 26.0) {
                check(alpha(list, CGPoint(x: w/2, y: h - 1.5)) > 0 && alpha(list, CGPoint(x: 8, y: h - 2)) > 0,
                      "expanded header still welds to the member row in the list")
            }
            // Edge parity (photo_AFC030AE): the welded header's top/side
            // hairline must keep BOTH halves, i.e. match an unmasked segment
            // pixel for pixel across the stroke, like the member rows' walls.
            let mask26: Bool = { if #available(iOS 26.0, *) { return true } else { return false } }()
            let ref = render(Color.clear.frame(width: w, height: h).background {
                Color.clear.modifier(FolderCardBackground(isDropTarget: false, isExpanded: true))
                    .padding(.horizontal, 6).padding(.top, 4)
            }, w: w, h: h, style: style)
            let welded = render(Color.clear.frame(width: w, height: h).background {
                Color.clear.modifier(FolderCardBackground(isDropTarget: false, isExpanded: true))
                    .mask {
                        if mask26 {
                            FolderWeldStrip(bottomGap: FolderCardPreviewShape.gap).fill(style: FillStyle(eoFill: true))
                        } else {
                            Rectangle().padding(-FolderWeldStrip.edgeBleed)
                        }
                    }
                    .padding(.horizontal, 6).padding(.top, 4)
            }, w: w, h: h, style: style)
            let px = 1 / ref.scale
            // The OUTER half of the stroke (outside the 6pt side / 4pt top
            // frame edge) is exactly what the old frame-sized mask removed.
            let side = stride(from: 4.5, to: 6.0, by: px).map { CGPoint(x: $0, y: h/2) }
            let right = stride(from: w - 6.0, to: w - 4.5, by: px).map { CGPoint(x: $0 + px/2, y: h/2) }
            let top = stride(from: 2.5, to: 4.0, by: px).map { CGPoint(x: w/2, y: $0) }
            let refA = (side + right + top).map { alpha(ref, $0) }, weldA = (side + right + top).map { alpha(welded, $0) }
            print("HEADER_EDGE style=\(style.rawValue) ref=\(refA) welded=\(weldA)")
            check(refA.contains { $0 > 0 } && zip(refA, weldA).allSatisfy { abs($0 - $1) <= 2 },
                  "welded header top/side hairline is as thick as an unmasked segment edge")
            let file = style == .light ? "folder-header-preview-light.png" : "folder-header-preview-dark.png"
            try? platter.pngData()?.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(file))
            try? list.pngData()?.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(file.replacingOccurrences(of: "preview", with: "list")))
        }
    }

    /// Regression: during folder collapse/expand in NativeAccordionController,
    /// all four rounded corners of the live folder container must stay free of
    /// rectangular spandrel residue (both mid-flight across .middle rows and
    /// near-closed across the .top header's bottom 16pt).
    func folderCollapseCornersCleanTest() {
        let controller = NativeAccordionController(viewport: AccordionViewportState(), bottomInset: 0)
        window!.rootViewController = controller
        let render: NativeAccordionController.Renderer = { group, _, role in
            switch role {
            case .label:
                return AnyView(Text("Groups").frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(UIColor.systemBackground)))
            case .folder:
                return AnyView(
                    ProductionFolderHeaderFixture(group: group)
                        .background {
                            Group {
                                if !group.isCollapsed && !group.ids.isEmpty {
                                    Color.clear
                                        .modifier(FolderCardBackground(isDropTarget: false, isExpanded: true))
                                        .padding(.horizontal, 6)
                                        .padding(.top, 4)
                                }
                            }
                            .transaction { $0.animation = nil }
                        }
                )
            case .member(let row):
                return wrappedDiagnosticRow(row, folder: true)
            }
        }
        for style in [UIUserInterfaceStyle.light, .dark] {
            controller.overrideUserInterfaceStyle = style
            controller.receive(sections(1, count: 6), render: render, allowAnimation: false)
            controller.view.layoutIfNeeded(); pump(0.15)
            // Trigger animated collapse of section 1 (6 members -> 0).
            controller.receive(sections(nil, count: 6), render: render, allowAnimation: true)
            for sample in [0.10, 0.16] {
                pump(sample)
                let p = controller.accordionLayout.reveal[1]
                guard p > 0.005 && p < 0.995 else { continue }
                let s = controller.accordionLayout.sections[1]
                let headerY = controller.accordionLayout.starts[1] + controller.accordionLayout.translation + s.labelHeight - controller.collection.contentOffset.y
                let cardTopY = headerY + 4
                let cardBottomY = headerY + s.headerHeight + max(0, min(s.fullHeight * p, s.fullHeight - 4))
                let w = controller.collection.bounds.width
                let img = UIGraphicsImageRenderer(bounds: controller.view.bounds).image { _ in
                    controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
                }
                let bg = rgb(img, CGPoint(x: 2, y: cardTopY + 30))
                // 1.5pt inside the bounding rect corners (well outside the 16pt arc):
                // distance from arc centre is ~20.5pt > 16pt, so must be pure page background.
                let corners = [
                    CGPoint(x: 7.5, y: cardTopY + 1.5),
                    CGPoint(x: w - 7.5, y: cardTopY + 1.5),
                    CGPoint(x: 7.5, y: cardBottomY - 1.5),
                    CGPoint(x: w - 7.5, y: cardBottomY - 1.5),
                ]
                for (ci, pt) in corners.enumerated() {
                    let c = rgb(img, pt)
                    print("COLLAPSE_CORNER style=\(style.rawValue) p=\(String(format: "%.3f", p)) corner=\(ci) rgb=\(c) bg=\(bg)")
                    check(zip(c, bg).allSatisfy { abs($0 - $1) <= 2 },
                          "collapse frame has no corner residue at corner \(ci) (style=\(style.rawValue), p=\(String(format: "%.2f", p)))")
                }
            }
            pump(0.25)
        }
        controller.stop()
    }
}
