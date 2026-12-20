import QuartzCore
import SwiftUI
import UIKit

private struct GroupedListCornerFixtureView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("AI Providers") {
                    Text("Manage Providers")
                    Text("Model Groups")
                    Text("Token Usage")
                }
                Section("Appearance") {
                    Text("Appearance")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
        }
        .modifier(NagramGroupedListEnvironmentModifier())
    }
}

private final class DynamicSectionShrinkModel: ObservableObject {
    @Published var collapsedToSingleSection: Bool = false
}

private struct DynamicSectionShrinkFixtureView: View {
    @ObservedObject var model: DynamicSectionShrinkModel

    var body: some View {
        NavigationStack {
            List {
                if !model.collapsedToSingleSection {
                    Section("Primary") {
                        Text("OpenAI")
                        Text("Anthropic")
                    }
                    Section("Cloud Templates") {
                        Text("OpenRouter")
                        Text("DeepSeek")
                    }
                    Section("Regional") {
                        Text("Kimi")
                    }
                    Section("Voice") {
                        Text("Doubao")
                    }
                    Section("Import") {
                        Text("Import JSON")
                    }
                } else {
                    Section("Credential") {
                        Text("API Key")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add Provider")
            .navigationBarTitleDisplayMode(.inline)
        }
        .modifier(NagramGroupedListEnvironmentModifier())
    }
}

extension AccordionTestApp {
    private func findGroupedCollectionView(in root: UIView) -> UICollectionView? {
        if let cv = root as? UICollectionView,
           cv.collectionViewLayout is UICollectionViewCompositionalLayout {
            return cv
        }
        for sub in root.subviews {
            if let found = findGroupedCollectionView(in: sub) { return found }
        }
        return nil
    }

    private func findSystemBgView(in cell: UICollectionViewListCell) -> UIView? {
        for sub in cell.subviews where sub !== cell.contentView {
            let name = NSStringFromClass(type(of: sub))
            if name.contains("SystemBackgroundView") || name.contains("ListCellBackground") {
                return sub
            }
        }
        return cell.backgroundView
    }

    private func samplePixel(_ image: UIImage, at point: CGPoint) -> (Int, Int, Int) {
        guard let cg = image.cgImage else { return (0, 0, 0) }
        let scale = image.scale
        let x = min(cg.width - 1, max(0, Int((point.x * scale).rounded())))
        let y = min(cg.height - 1, max(0, Int((point.y * scale).rounded())))
        let pixel = UnsafeMutablePointer<UInt8>.allocate(capacity: 4)
        pixel.initialize(repeating: 0, count: 4)
        defer { pixel.deinitialize(count: 4); pixel.deallocate() }
        let ctx = CGContext(
            data: pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        if let cropped = cg.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) {
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }

    func groupedListCornerTest() {
        if #available(iOS 26.0, *) {
            print("GROUPED_LIST_CORNER_SKIP_IOS26"); fflush(stdout)
            return
        }

        UserDefaults.standard.set(true, forKey: LiquidGlassLegacySettings.defaultsKey)
        NagramGroupedListStyler.installIfNeeded()

        let host = UIHostingController(rootView: GroupedListCornerFixtureView())
        host.overrideUserInterfaceStyle = .dark
        window!.rootViewController = host
        host.view.layoutIfNeeded()
        pump(0.5)

        guard let cv = findGroupedCollectionView(in: host.view) else {
            check(false, "grouped List hosts a real UICollectionViewCompositionalLayout")
            return
        }
        cv.layoutIfNeeded()
        pump(0.2)

        guard let s0r0 = cv.cellForItem(at: IndexPath(item: 0, section: 0)) as? UICollectionViewListCell,
              let s0r1 = cv.cellForItem(at: IndexPath(item: 1, section: 0)) as? UICollectionViewListCell,
              let s0r2 = cv.cellForItem(at: IndexPath(item: 2, section: 0)) as? UICollectionViewListCell,
              let s1r0 = cv.cellForItem(at: IndexPath(item: 0, section: 1)) as? UICollectionViewListCell else {
            check(false, "all 4 grouped settings cells are visible UICollectionViewListCells")
            return
        }

        guard let bg00 = findSystemBgView(in: s0r0),
              let bg01 = findSystemBgView(in: s0r1),
              let bg02 = findSystemBgView(in: s0r2),
              let bg10 = findSystemBgView(in: s1r0) else {
            check(false, "each grouped cell exposes _UISystemBackgroundView in subviews")
            return
        }

        let topTwo: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        let bottomTwo: CACornerMask = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        let allFour: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]

        print("GROUPED_CELL_ON s0r0=(h=\(s0r0.bounds.height),r=\(bg00.layer.cornerRadius),m=\(bg00.layer.maskedCorners.rawValue)) s0r1=(r=\(bg01.layer.cornerRadius),m=\(bg01.layer.maskedCorners.rawValue)) s0r2=(r=\(bg02.layer.cornerRadius),m=\(bg02.layer.maskedCorners.rawValue)) s1r0=(h=\(s1r0.bounds.height),r=\(bg10.layer.cornerRadius),m=\(bg10.layer.maskedCorners.rawValue))")
        fflush(stdout)

        check(s1r0.bounds.height >= 55.5, "single-row settings cell has 56pt min height")
        check(abs(bg00.layer.cornerRadius - 20.0) < 0.5 && bg00.layer.maskedCorners == topTwo && bg00.layer.masksToBounds,
              "multi-row first cell gets 20pt top-only corners")
        check(bg01.layer.cornerRadius < 0.5 && bg01.layer.maskedCorners.isEmpty,
              "multi-row middle cell stays square (0pt)")
        check(abs(bg02.layer.cornerRadius - 20.0) < 0.5 && bg02.layer.maskedCorners == bottomTwo && bg02.layer.masksToBounds,
              "multi-row last cell gets 20pt bottom-only corners")
        check(abs(bg10.layer.cornerRadius - 20.0) < 0.5 && bg10.layer.maskedCorners == allFour && bg10.layer.masksToBounds,
              "single-row cell gets 20pt rounded corners")

        // Pixel-level proof on the single-row card:
        // At (4pt, 4pt) from top-left, hypot(20-4, 20-4) = 22.63 > 20 (outside 20pt corner -> black grouped bg),
        // whereas hypot(10-4, 10-4) = 8.49 < 10 (inside 10pt corner -> dark-gray card fill).
        let onImage = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try? onImage.pngData()?.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("grouped-20pt-on.png"))
        let cardFrameOn = s1r0.convert(s1r0.bounds, to: host.view)
        let cornerPxOn = samplePixel(onImage, at: CGPoint(x: cardFrameOn.minX + 4, y: cardFrameOn.minY + 4))
        let fillPxOn = samplePixel(onImage, at: CGPoint(x: cardFrameOn.minX + 20, y: cardFrameOn.midY))
        print("GROUPED_PIXEL_ON card=\(cardFrameOn) corner4x4=\(cornerPxOn) fill=\(fillPxOn)")
        fflush(stdout)
        check(cornerPxOn.0 < 10 && cornerPxOn.1 < 10 && cornerPxOn.2 < 10,
              "composited (4,4) corner pixel is outside 20pt card corner (pure grouped background)")
        check(fillPxOn.0 >= 18 && fillPxOn.1 >= 18 && fillPxOn.2 >= 18,
              "composited interior pixel shows dark card fill")

        // Live toggle OFF restores native 10pt corners immediately without restart.
        UserDefaults.standard.set(false, forKey: LiquidGlassLegacySettings.defaultsKey)
        NotificationCenter.default.post(name: LiquidGlassLegacySettings.didChangeNotification, object: nil)
        host.view.layoutIfNeeded()
        cv.layoutIfNeeded()
        pump(0.4)

        if let restoredBg10 = findSystemBgView(in: s1r0) {
            print("GROUPED_CELL_OFF s1r0=(h=\(s1r0.bounds.height),r=\(restoredBg10.layer.cornerRadius))")
            fflush(stdout)
            check(abs(restoredBg10.layer.cornerRadius - 10.0) < 1.5,
                  "toggling glass OFF restores native 10pt grouped corners")
        }
        let offImage = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try? offImage.pngData()?.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("grouped-20pt-off.png"))
        let cardFrameOff = s1r0.convert(s1r0.bounds, to: host.view)
        let cornerPxOff = samplePixel(offImage, at: CGPoint(x: cardFrameOff.minX + 4, y: cardFrameOff.minY + 4))
        print("GROUPED_PIXEL_OFF card=\(cardFrameOff) corner4x4=\(cornerPxOff)")
        fflush(stdout)
        check(cornerPxOff.0 >= 18 && cornerPxOff.1 >= 18 && cornerPxOff.2 >= 18,
              "composited (4,4) corner pixel flips back to card fill under native 10pt corner")

        UserDefaults.standard.set(true, forKey: LiquidGlassLegacySettings.defaultsKey)
        NotificationCenter.default.post(name: LiquidGlassLegacySettings.didChangeNotification, object: nil)
        host.view.layoutIfNeeded()
        cv.layoutIfNeeded()
        pump(0.3)

        // Custom theme isolation proof: data rows take groupedCardBackground while
        // section header supplementary UICollectionViewListCells stay transparent on
        // groupedPageBackground (never painted as stacked rounded pills).
        AppThemeGroupedSurfaceStyler.installIfNeeded()
        let prevCustomActive = NagramOpticsThemeBridge.isCustomThemeActive
        let prevGroupedPage = NagramOpticsThemeBridge.groupedPageBackground
        let prevGroupedCard = NagramOpticsThemeBridge.groupedCardBackground
        let testPageBg = UIColor(red: 16.0 / 255.0, green: 24.0 / 255.0, blue: 36.0 / 255.0, alpha: 1.0)
        let testCardBg = UIColor(red: 40.0 / 255.0, green: 76.0 / 255.0, blue: 120.0 / 255.0, alpha: 1.0)
        NagramOpticsThemeBridge.isCustomThemeActive = { true }
        NagramOpticsThemeBridge.groupedPageBackground = { testPageBg }
        NagramOpticsThemeBridge.groupedCardBackground = { testCardBg }
        NotificationCenter.default.post(name: NagramOpticsThemeBridge.themeDidChangeNotification, object: nil)
        host.view.layoutIfNeeded()
        cv.layoutIfNeeded()
        pump(0.35)

        check(NagramGroupedListMetrics.iOS16InterSectionSpacingDelta == 0.0,
              "iOS 16 keeps flush 0.0 interSectionSpacing so section decoration views never split with a horizontal stripe")

        let themedImage = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        let themedCardFrame = s1r0.convert(s1r0.bounds, to: host.view)
        let themedCardPx = samplePixel(themedImage, at: CGPoint(x: themedCardFrame.maxX - 24, y: themedCardFrame.midY))
        print("GROUPED_THEME_CARD px=\(themedCardPx)")
        fflush(stdout)
        check(themedCardPx.2 >= 95 && themedCardPx.2 > themedCardPx.0 + 40,
              "custom theme paints grouped data row card fill (\(themedCardPx))")

        // Verify inter-section left gutter has zero horizontal stripe and reflects
        // the themed groupedPageBackground seamlessly across the section boundary.
        let s0r2Frame = s0r2.convert(s0r2.bounds, to: host.view)
        let gapStartY = s0r2Frame.maxY + 1.0
        let gapEndY = themedCardFrame.minY - 1.0
        if gapEndY > gapStartY + 4.0 {
            var minB = 255, maxB = 0
            var minR = 255, maxR = 0
            let steps = 6
            for i in 0...steps {
                let y = gapStartY + (gapEndY - gapStartY) * (CGFloat(i) / CGFloat(steps))
                let px = samplePixel(themedImage, at: CGPoint(x: 6.0, y: y))
                minR = min(minR, px.0); maxR = max(maxR, px.0)
                minB = min(minB, px.2); maxB = max(maxB, px.2)
            }
            print("GROUPED_THEME_GAP_GUTTER r=[\(minR)..\(maxR)] b=[\(minB)..\(maxB)]")
            fflush(stdout)
            check((maxR - minR) <= 6 && (maxB - minB) <= 6,
                  "inter-section gutter stays uniform with zero horizontal seam (r=[\(minR)..\(maxR)], b=[\(minB)..\(maxB)])")
            check(minB >= 24 && minB > minR + 8,
                  "section background decoration views adopt themed groupedPageBackground instead of native black (r=\(minR), b=\(minB))")
        }

        let headers = cv.visibleSupplementaryViews(ofKind: UICollectionView.elementKindSectionHeader)
        let headerView: UIView? = headers.first ?? cv.subviews.first(where: {
            let name = NSStringFromClass(type(of: $0))
            return (name.contains("Header") || name.contains("Footer")) && !$0.isHidden && $0.bounds.height > 8.0
        })
        check(headerView != nil, "grouped list exposes visible section header supplementary views")
        if let header = headerView {
            let headerFrame = header.convert(header.bounds, to: host.view)
            let headerPx = samplePixel(themedImage, at: CGPoint(x: headerFrame.maxX - 24, y: headerFrame.midY))
            print("GROUPED_THEME_HEADER frame=\(headerFrame) px=\(headerPx)")
            fflush(stdout)
            check(headerPx.2 < 70 && headerPx.2 < themedCardPx.2 - 35,
                  "section header stays transparent over grouped page canvas instead of card fill (\(headerPx) vs card \(themedCardPx))")
        }

        NagramOpticsThemeBridge.isCustomThemeActive = prevCustomActive
        NagramOpticsThemeBridge.groupedPageBackground = prevGroupedPage
        NagramOpticsThemeBridge.groupedCardBackground = prevGroupedCard
        NotificationCenter.default.post(name: NagramOpticsThemeBridge.themeDidChangeNotification, object: nil)
        pump(0.25)

        // Wallpaper tint scoping proof: chat-scoped NagramGlassUIView (usesWallpaperTint = true)
        // preserves visible pastel wallpaper hue (Aurora lavender, never clipped to pure white)
        // while non-chat glass stays neutral.
        let prevWpTint = NagramOpticsThemeBridge.activeWallpaperTintColor
        NagramOpticsThemeBridge.activeWallpaperTintColor = { isDark in
            isDark
                ? UIColor(red: 0.13, green: 0.12, blue: 0.22, alpha: 0.82)
                : UIColor(red: 213.0 / 255.0, green: 214.0 / 255.0, blue: 245.0 / 255.0, alpha: 0.80)
        }
        let sampleStage = UIView(frame: CGRect(x: 0, y: 0, width: 160, height: 60))
        sampleStage.overrideUserInterfaceStyle = .light
        sampleStage.backgroundColor = UIColor(red: 230.0 / 255.0, green: 228.0 / 255.0, blue: 252.0 / 255.0, alpha: 1.0)
        let chatGlass = NagramGlassUIView(frame: CGRect(x: 8, y: 8, width: 64, height: 44))
        chatGlass.overrideUserInterfaceStyle = .light
        chatGlass.usesWallpaperTint = true
        let homeGlass = NagramGlassUIView(frame: CGRect(x: 88, y: 8, width: 64, height: 44))
        homeGlass.overrideUserInterfaceStyle = .light
        homeGlass.usesWallpaperTint = false
        sampleStage.addSubview(chatGlass)
        sampleStage.addSubview(homeGlass)
        chatGlass.refreshTheme()
        homeGlass.refreshTheme()
        sampleStage.layoutIfNeeded()
        let glassImg = UIGraphicsImageRenderer(bounds: sampleStage.bounds).image { ctx in
            sampleStage.layer.render(in: ctx.cgContext)
        }
        let chatGlassPx = samplePixel(glassImg, at: CGPoint(x: 40, y: 30))
        let homeGlassPx = samplePixel(glassImg, at: CGPoint(x: 120, y: 30))
        print("WALLPAPER_GLASS_SCOPE chat=\(chatGlassPx) home=\(homeGlassPx)")
        fflush(stdout)
        check(chatGlassPx.2 > chatGlassPx.0 + 20,
              "chat-scoped NagramGlassUIView visibly preserves pastel lavender wallpaper tint instead of clipping to white (\(chatGlassPx))")
        check((homeGlassPx.2 - homeGlassPx.0) <= 10,
              "non-chat NagramGlassUIView stays near-neutral white even over lavender backdrop (\(homeGlassPx))")
        NagramOpticsThemeBridge.activeWallpaperTintColor = prevWpTint

        // Regression: dynamic section-count shrinkage inside a single `.insetGrouped` List
        // (matching AddProviderView switching from multi-section type picker to 1-section credential step)
        // must never trap on stale departing `visibleCells` sections and must keep surviving corners styled.
        let shrinkModel = DynamicSectionShrinkModel()
        let shrinkHost = UIHostingController(rootView: DynamicSectionShrinkFixtureView(model: shrinkModel))
        shrinkHost.overrideUserInterfaceStyle = .dark
        window!.rootViewController = shrinkHost
        shrinkHost.view.layoutIfNeeded()
        pump(0.45)
        if let shrinkCV = findGroupedCollectionView(in: shrinkHost.view) {
            shrinkCV.layoutIfNeeded()
            check(shrinkCV.numberOfSections == 5,
                  "AddProvider-style fixture starts with 5 grouped sections before step transition")
            shrinkModel.collapsedToSingleSection = true
            shrinkHost.view.layoutIfNeeded()
            shrinkCV.layoutIfNeeded()
            pump(0.45)
            check(shrinkCV.numberOfSections == 1,
                  "AddProvider-style fixture shrinks from 5 sections to 1 without crashing NagramGroupedListStyler")
            if let survivingCell = shrinkCV.cellForItem(at: IndexPath(item: 0, section: 0)) as? UICollectionViewListCell,
               let survivingBg = findSystemBgView(in: survivingCell) {
                check(abs(survivingBg.layer.cornerRadius - 20.0) < 0.5 && survivingBg.layer.maskedCorners == allFour,
                      "surviving single-row cell after section shrink retains 20pt all-four corners")
            }
            shrinkModel.collapsedToSingleSection = false
            shrinkHost.view.layoutIfNeeded()
            shrinkCV.layoutIfNeeded()
            pump(0.35)
            check(shrinkCV.numberOfSections == 5,
                  "AddProvider-style fixture expands back from 1 section to 5 cleanly")
        } else {
            check(false, "DynamicSectionShrinkFixtureView hosts a real UICollectionViewCompositionalLayout")
        }

        print("GROUPED_LIST_CORNER_UIKIT_PASS radius=20"); fflush(stdout)
        settingsBackCapsuleTest()
    }

    private func settingsBackCapsuleTest() {
        if #available(iOS 26.0, *) {
            print("SETTINGS_BACK_CAPSULE_SKIP_IOS26"); fflush(stdout)
            return
        }

        final class StackModel: ObservableObject {
            @Published var path: [String] = []
        }

        struct SettingsNavFixture: View {
            @ObservedObject var model: StackModel
            var body: some View {
                NavigationStack(path: $model.path) {
                    List {
                        Text("Providers")
                    }
                    .navigationTitle("Settings")
                    .navigationBarTitleDisplayMode(.inline)
                    .nagramSettingsTrailingBar {
                        Button {} label: {
                            Text("Done")
                                .modifier(LiquidGlassNavBarPillChrome())
                        }
                    }
                    .navigationDestination(for: String.self) { dest in
                        List { Text(dest) }
                            .navigationTitle(dest)
                            .navigationBarTitleDisplayMode(.inline)
                            .nagramSettingsTrailingBar {
                                Button {} label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 16, weight: .medium))
                                        .modifier(LiquidGlassNavBarIconChrome())
                                }
                            }
                    }
                }
                .modifier(NagramSettingsChrome())
            }
        }

        UserDefaults.standard.set(true, forKey: LiquidGlassLegacySettings.defaultsKey)
        let model = StackModel()
        let host = UIHostingController(rootView: SettingsNavFixture(model: model))
        window!.rootViewController = host
        host.view.layoutIfNeeded()
        pump(0.45)

        guard let nav = findNavigation(host) else {
            check(false, "SettingsNavFixture hosts a real UINavigationController")
            return
        }

        // Root screen (depth 1): persistent `<` capsule hidden, no spacer item,
        // and `.nagramSettingsTrailingBar` mounts visible on `nav.view` with
        // unparented `hostingController` (iOS 16 `UIViewControllerHierarchyInconsistency` guard).
        let rootVC = nav.viewControllers.first
        let rootHasSpacer = rootVC?.navigationItem.leftBarButtonItems?.contains(where: { $0.customView is NagramSettingsBackSpacerView }) ?? false
        let rootPersistentBtn = nav.navigationBar.subviews.compactMap { $0 as? NagramSettingsBackCapsuleButton }.first
        check(!rootHasSpacer && (rootPersistentBtn == nil || rootPersistentBtn!.isHidden),
              "root Settings screen does not show a back capsule")
        let rootTrailingHosts = nav.view.subviews.compactMap { $0 as? NagramSettingsTrailingHostView }
        let visibleRootTrailing = rootTrailingHosts.filter { !$0.isHidden && $0.alpha > 0.99 }
        check(visibleRootTrailing.count == 1
              && visibleRootTrailing.allSatisfy { $0.hostingController.parent == nil },
              "root Settings .nagramSettingsTrailingBar mounts visible on nav.view with unparented hostingController")
        check(NagramHorizontalSlideTransitionDelegate.canBeginRootDismiss(in: host),
              "horizontal right-swipe dismiss is enabled at Settings root (depth 1)")

        // Push 2 levels: Settings -> Providers -> Detail.
        model.path = ["Providers", "Provider Detail"]
        host.view.layoutIfNeeded()
        pump(0.5)
        check(nav.viewControllers.count >= 2, "pushing settings path creates child view controllers")
        check(!NagramHorizontalSlideTransitionDelegate.canBeginRootDismiss(in: host),
              "horizontal right-swipe dismiss yields to UINavigationController pop on Settings sub-pages (depth >= 2)")
        let pushedTrailingHosts = nav.view.subviews.compactMap { $0 as? NagramSettingsTrailingHostView }
        let visiblePushedTrailing = pushedTrailingHosts.filter { !$0.isHidden && $0.alpha > 0.99 }
        check(visiblePushedTrailing.count == 1
              && visiblePushedTrailing.allSatisfy { $0.hostingController.parent == nil },
              "pushed Settings screen keeps exactly one visible unparented trailing host on nav.view")

        let persistentButtons = nav.navigationBar.subviews.compactMap { $0 as? NagramSettingsBackCapsuleButton }
        check(persistentButtons.count == 1, "UINavigationBar hosts a single persistent circular < glass back capsule")
        if let btn = persistentButtons.first {
            check(!btn.isHidden && btn.alpha > 0.99,
                  "persistent < glass back capsule is visible at depth >= 2")
            check(abs(btn.bounds.width - 44.0) < 0.5 && abs(btn.bounds.height - 44.0) < 0.5,
                  "persistent back capsule defaults to Nagram 44x44pt nav chrome diameter")
        }

        // Push depth 3 -> verify the EXACT SAME persistent `<` button instance stays
        // mounted and visible with zero recreation or cross-fade flicker.
        let persistentBeforeThirdPush = persistentButtons.first
        model.path = ["Providers", "Provider Detail", "Sub Detail"]
        host.view.layoutIfNeeded()
        pump(0.5)
        let persistentAfterThirdPush = nav.navigationBar.subviews.compactMap { $0 as? NagramSettingsBackCapsuleButton }.first
        check(persistentBeforeThirdPush != nil && persistentBeforeThirdPush === persistentAfterThirdPush
              && persistentAfterThirdPush?.isHidden == false && (persistentAfterThirdPush?.alpha ?? 0) > 0.99,
              "depth >= 2 push keeps exact same persistent < glass capsule mounted and visible with zero flicker")

        for idx in 1..<nav.viewControllers.count {
            let vc = nav.viewControllers[idx]
            let firstCustom = vc.navigationItem.leftBarButtonItems?.first?.customView
            check(vc.navigationItem.hidesBackButton, "pushed settings VC[\(idx)] hides legacy text back button")
            check(firstCustom is NagramSettingsBackSpacerView, "pushed settings VC[\(idx)] reserves leading slot via transparent NagramSettingsBackSpacerView")
        }

        // Managed settings navigation bar suppresses light-mode capsule drop shadow.
        check(nav.navigationBar.nagramSuppressesLightModeGlassShadow,
              "settings navigation bar suppresses light-mode glass capsule drop shadow")

        // Simulate SwiftUI `.searchable` / toolbar update resetting hidesBackButton,
        // leftItemsSupplementBackButton, and leftBarButtonItems. Must be blocked
        // synchronously (zero pump!) so `< Settings` can never flash for 1-2 frames.
        if let topVC = nav.topViewController, nav.viewControllers.count > 1 {
            topVC.navigationItem.hidesBackButton = false
            topVC.navigationItem.setHidesBackButton(false, animated: true)
            topVC.navigationItem.leftItemsSupplementBackButton = true
            topVC.navigationItem.leftBarButtonItems = nil
            let syncSpacerCount = (topVC.navigationItem.leftBarButtonItems ?? [])
                .filter { $0.customView is NagramSettingsBackSpacerView }
                .count
            check(topVC.navigationItem.hidesBackButton && !topVC.navigationItem.leftItemsSupplementBackButton && syncSpacerCount == 1,
                  "synchronous UINavigationItem swizzle blocks hidesBackButton/leftItemsSupplementBackButton/leftBarButtonItems reset with zero frame flash")
        }

        // Verify global UISearchBar / UISearchTextField Nagram 44pt / 22pt capsule styling,
        // 14pt top clearance below top 44pt nav capsules (even inside UIKit's 52pt drawer),
        // icon right-shift, active 44pt circular `×` glass close capsule, active-search
        // back-button hiding, and glass-OFF restoration.
        let testSearchBar = UISearchBar(frame: CGRect(x: 0, y: 44, width: 320, height: 52))
        nav.navigationBar.addSubview(testSearchBar)
        testSearchBar.layoutIfNeeded()
        testSearchBar.searchTextField.layoutIfNeeded()
        let fittedSearchSize = testSearchBar.sizeThatFits(CGSize(width: 320, height: 44))
        check(fittedSearchSize.height >= 59.5,
              "UISearchBar expands height to >= 60pt (Nagram NavigationBarSearchContentNode.nominalHeight)")
        if let bgImg = testSearchBar.searchFieldBackgroundImage(for: .normal) {
            check(abs(bgImg.size.height - 44.0) < 0.5,
                  "UISearchBar applies Nagram 44pt-tall stretchable capsule searchFieldBackgroundImage by default")
        } else {
            check(false, "UISearchBar applies Nagram 44pt-tall stretchable capsule searchFieldBackgroundImage by default")
        }
        check(testSearchBar.positionAdjustment(for: .search).horizontal >= 5.5,
              "UISearchBar shifts magnifying glass right inside 22pt capsule radius")
        let tfHeight = testSearchBar.searchTextField.bounds.height
        if tfHeight > 1 {
            check(abs(tfHeight - 44.0) < 0.75
                  && abs(testSearchBar.searchTextField.layer.cornerRadius - 22.0) < 0.75
                  && testSearchBar.searchTextField.layer.cornerCurve == .circular,
                  "UISearchTextField renders at Nagram 44pt height with 22pt full circular capsule corner radius by default when Liquid Glass is ON")
        }
        if let backBtn = nav.navigationBar.subviews.compactMap({ $0 as? NagramSettingsBackCapsuleButton }).first {
            let backFrameInNav = backBtn.convert(backBtn.bounds, to: nav.navigationBar)
            let fieldFrameInNav = testSearchBar.searchTextField.convert(testSearchBar.searchTextField.bounds, to: nav.navigationBar)
            let gapBelowBack = fieldFrameInNav.minY - backFrameInNav.maxY
            print("SEARCH_BAR_TOP_GAP backMaxY=\(backFrameInNav.maxY) fieldMinY=\(fieldFrameInNav.minY) gap=\(gapBelowBack)")
            fflush(stdout)
            check(gapBelowBack >= 12.0 && !testSearchBar.clipsToBounds,
                  "UISearchTextField preserves >= 12pt breathing gap below 44pt top nav capsule without clipping inside 52pt drawer")
        }

        // Activating search (`setShowsCancelButton(true, animated: true)`) replaces native
        // blue Cancel text with a 44×44pt circular Liquid Glass `×` overlay AND hides the
        // persistent `<` back capsule so it never overlaps the search field.
        testSearchBar.setShowsCancelButton(true, animated: true)
        testSearchBar.setNeedsLayout()
        testSearchBar.layoutIfNeeded()
        pump(0.15)
        nav.navigationBar.setNeedsLayout()
        nav.navigationBar.layoutIfNeeded()
        if let persistentDuringSearch = nav.navigationBar.subviews.compactMap({ $0 as? NagramSettingsBackCapsuleButton }).first {
            check(persistentDuringSearch.isHidden,
                  "persistent < back capsule hides immediately when search activates")
        }
        var foundCancelOverlay: UIView?
        var foundCancelBtn: UIButton?
        var scanQueue: [UIView] = testSearchBar.subviews
        var scanIdx = 0
        while scanIdx < scanQueue.count {
            let v = scanQueue[scanIdx]
            scanIdx += 1
            if v === testSearchBar.searchTextField { continue }
            if let btn = v as? UIButton {
                if let ov = btn.subviews.first(where: { NSStringFromClass(type(of: $0)).contains("NagramSearchCancelGlassOverlay") }) {
                    foundCancelBtn = btn
                    foundCancelOverlay = ov
                    break
                }
            }
            scanQueue.append(contentsOf: v.subviews)
        }
        print("SEARCH_CANCEL_CHECK btn=\(String(describing: foundCancelBtn)) overlayFrame=\(String(describing: foundCancelOverlay?.frame)) titleHidden=\(String(describing: foundCancelBtn?.titleLabel?.isHidden)) titleAlpha=\(String(describing: foundCancelBtn?.titleLabel?.alpha))")
        fflush(stdout)
        check(foundCancelBtn != nil && foundCancelOverlay != nil
              && abs((foundCancelOverlay?.bounds.width ?? 0) - 44.0) < 0.75
              && abs((foundCancelOverlay?.bounds.height ?? 0) - 44.0) < 0.75
              && ((foundCancelBtn?.titleLabel?.isHidden ?? true) || (foundCancelBtn?.titleLabel?.alpha ?? 0) < 0.05),
              "active UISearchBar replaces Cancel text with 44x44pt circular Liquid Glass xmark overlay by default and hides blue title")
        testSearchBar.setShowsCancelButton(false, animated: false)
        testSearchBar.setNeedsLayout()
        testSearchBar.layoutIfNeeded()
        pump(0.1)
        nav.navigationBar.setNeedsLayout()
        nav.navigationBar.layoutIfNeeded()

        // Toggle Capsule & Icon Size to Compact (40pt) live and verify back capsule + search bar shrink to 40pt, then restore default 44pt.
        UserDefaults.standard.set(true, forKey: LiquidGlassChromeSizeSettings.defaultsKey)
        NotificationCenter.default.post(name: LiquidGlassChromeSizeSettings.didChangeNotification, object: nil)
        pump(0.2)
        nav.navigationBar.layoutIfNeeded()
        testSearchBar.layoutIfNeeded()
        if let btn = nav.navigationBar.subviews.compactMap({ $0 as? NagramSettingsBackCapsuleButton }).first {
            check(abs(btn.bounds.width - 40.0) < 0.5 && abs(btn.bounds.height - 40.0) < 0.5,
                  "toggling Compact (40pt) resizes persistent back capsule to 40x40pt live")
        }
        if let compactImg = testSearchBar.searchFieldBackgroundImage(for: .normal) {
            check(abs(compactImg.size.height - 40.0) < 0.5,
                  "toggling Compact (40pt) updates UISearchBar capsule image to 40pt live")
        }
        UserDefaults.standard.removeObject(forKey: LiquidGlassChromeSizeSettings.defaultsKey)
        NotificationCenter.default.post(name: LiquidGlassChromeSizeSettings.didChangeNotification, object: nil)
        pump(0.2)

        // Verify NagramGlassActionSheetInterceptor recognizes standard .actionSheet,
        // plain confirmation .alert, and textField-bearing .alert UIAlertControllers.
        let sampleSheet = UIAlertController(title: "Feedback", message: nil, preferredStyle: .actionSheet)
        sampleSheet.addAction(UIAlertAction(title: "Report Bug", style: .default) { _ in })
        sampleSheet.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in })
        check(NagramGlassActionSheetInterceptor.shouldStyle(sampleSheet),
              "NagramGlassActionSheetInterceptor captures UIAlertAction handlers and qualifies .actionSheet for glass styling")

        let sampleConfirmAlert = UIAlertController(title: "Stop this task?", message: "Current response and tools will stop.", preferredStyle: .alert)
        sampleConfirmAlert.addAction(UIAlertAction(title: "Keep Running", style: .cancel) { _ in })
        sampleConfirmAlert.addAction(UIAlertAction(title: "Stop", style: .destructive) { _ in })
        check(NagramGlassActionSheetInterceptor.shouldStyle(sampleConfirmAlert),
              "NagramGlassActionSheetInterceptor qualifies textField-less .alert confirmation dialogs for glass styling")

        let sampleInputAlert = UIAlertController(title: "Rename", message: nil, preferredStyle: .alert)
        sampleInputAlert.addTextField { _ in }
        sampleInputAlert.addAction(UIAlertAction(title: "Save", style: .default) { _ in })
        check(NagramGlassActionSheetInterceptor.shouldStyle(sampleInputAlert),
              "NagramGlassActionSheetInterceptor qualifies textField-bearing .alert dialogs for glass styling")

        if let pop = nav.interactivePopGestureRecognizer, let delegate = pop.delegate {
            let allowsPop = delegate.gestureRecognizerShouldBegin?(pop) ?? true
            check(allowsPop, "interactive edge swipe-back remains enabled on pushed settings screen")
        }

        // Tapping the persistent `<` glass capsule pops the top settings screen.
        let countBeforeTap = nav.viewControllers.count
        if let persistentBtn = nav.navigationBar.subviews.compactMap({ $0 as? NagramSettingsBackCapsuleButton }).first {
            persistentBtn.sendActions(for: .touchUpInside)
            pump(0.5)
            check(nav.viewControllers.count == countBeforeTap - 1, "tapping persistent < glass capsule pops top settings controller")
        }

        // Toggling Liquid Glass OFF immediately restores native back button & search bar.
        UserDefaults.standard.set(false, forKey: LiquidGlassLegacySettings.defaultsKey)
        NotificationCenter.default.post(name: LiquidGlassLegacySettings.didChangeNotification, object: nil)
        pump(0.35)
        let persistentAfterOff = nav.navigationBar.subviews.compactMap { $0 as? NagramSettingsBackCapsuleButton }
        if let pushedVC = nav.topViewController, nav.viewControllers.count > 1 {
            let hasSpacerAfterOff = pushedVC.navigationItem.leftBarButtonItems?.contains(where: { $0.customView is NagramSettingsBackSpacerView }) ?? false
            check(persistentAfterOff.isEmpty && !hasSpacerAfterOff && !pushedVC.navigationItem.hidesBackButton && !nav.navigationBar.nagramSuppressesLightModeGlassShadow,
                  "toggling glass OFF removes persistent back capsule and restores native settings back button immediately")
        }
        check(testSearchBar.searchFieldBackgroundImage(for: .normal) == nil
              && testSearchBar.searchTextField.layer.borderWidth < 0.1,
              "toggling glass OFF restores native UISearchBar background image and UISearchTextField border immediately")
        testSearchBar.removeFromSuperview()

        UserDefaults.standard.set(true, forKey: LiquidGlassLegacySettings.defaultsKey)
        NotificationCenter.default.post(name: LiquidGlassLegacySettings.didChangeNotification, object: nil)
        model.path = []
        host.view.layoutIfNeeded()
        pump(0.6)
        let restoredRootTrailing = nav.view.subviews
            .compactMap { $0 as? NagramSettingsTrailingHostView }
            .filter { !$0.isHidden && $0.alpha > 0.99 }
        check(restoredRootTrailing.count == 1
              && restoredRootTrailing.allSatisfy { $0.hostingController.parent == nil },
              "popping back to root Settings restores visible unparented Done trailing host without hierarchy crash")
        check(NagramHorizontalSlideTransitionDelegate.canBeginRootDismiss(in: host),
              "horizontal right-swipe dismiss re-enables immediately after popping back to Settings root")

        // Live UIKit present & dismiss round-trip using NagramHorizontalSlideTransitionDelegate
        // (left->right enter, left->right exit, pan gesture attached, onDidDismiss fires).
        let coverDelegate = NagramHorizontalSlideTransitionDelegate()
        var didFireDismissCallback = false
        coverDelegate.onDidDismiss = { didFireDismissCallback = true }
        let coverVC = UIHostingController(rootView: Text("Horizontal Settings Cover"))
        coverDelegate.attach(to: coverVC)
        check(coverVC.modalPresentationStyle == .fullScreen
              && coverVC.transitioningDelegate === coverDelegate
              && (coverVC.view.gestureRecognizers?.contains(where: { $0 is UIPanGestureRecognizer }) ?? false),
              "NagramHorizontalSlideTransitionDelegate configures .fullScreen horizontal animator and root pan gesture")
        host.present(coverVC, animated: true)
        pump(0.55)
        check(host.presentedViewController === coverVC,
              "NagramHorizontalSlideAnimator presents full-screen Settings cover left-to-right cleanly")
        coverVC.dismiss(animated: true)
        pump(0.55)
        check(host.presentedViewController == nil && didFireDismissCallback,
              "NagramHorizontalSlideAnimator dismisses Settings cover left-to-right cleanly and invokes onDidDismiss")
        coverDelegate.detach()
        print("SETTINGS_BACK_CAPSULE_UIKIT_PASS diameter=44 compact_toggle=40"); fflush(stdout)
    }
}
