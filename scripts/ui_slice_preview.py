#!/usr/bin/env python3
"""Lightweight iOS Simulator UI slice previewer for Liquid Glass & Nagram sheets.

Compiles ONLY `LiquidGlassSurface.swift`, `LiquidGlassPopoverMenu.swift`, and a
minimal preview host into a ~1 MB simulator app (no libish, FFmpeg, AOJIT, or
extensions) and captures Light + Dark mode PNG screenshots. Supports passing a
`ui-tweaks.json` file via `--tweaks` (mapped to `MINIS_UI_TWEAKS_PATH`).
"""
import argparse
import json
import os
import pathlib
import platform
import plistlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
SUPPORT = ROOT / 'src/ios/Views/ContentView/Support'

PREVIEW_HOST_SWIFT = r'''import SwiftUI
import UIKit

@main
struct UIPreviewHostApp: App {
    @State private var showSheet = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                LinearGradient(
                    colors: [Color.blue.opacity(0.35), Color.purple.opacity(0.28), Color.orange.opacity(0.25)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        Button {} label: {
                            Image(systemName: "chevron.backward")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .modifier(LiquidGlassSurface(shape: Circle(), style: .navBarButton, softTopChrome: true))
                        }
                        .buttonStyle(.plain)

                        VStack(spacing: 1) {
                            Text("Session Title Preview")
                                .font(.system(size: 15, weight: .semibold))
                                .lineLimit(1)
                            Text("Gemini 4 Hydrogen · High")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .modifier(LiquidGlassNavTitleCapsule(maxWidth: 220, softTopChrome: true, chatTitleFinish: true))

                        Button {} label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .modifier(LiquidGlassSurface(shape: Circle(), style: .navBarButton, softTopChrome: true))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 16)

                    Spacer()

                    HStack {
                        Text("Message composer glass preview...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .modifier(LiquidGlassSurface(shape: Capsule(), style: .composer))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
            }
            .sheet(isPresented: $showSheet) {
                NavigationStack {
                    NagramSheetScrollView {
                        NagramGlassSection(header: "Appearance & Glass") {
                            NagramSettingsRowLabel(
                                title: "Provider Instances",
                                subtitle: "4 active",
                                systemIcon: "server.rack",
                                palette: .blue
                            )
                            NagramSettingsDivider()
                            NagramSettingsRowLabel(
                                title: "Model Groups",
                                subtitle: "Default · Reasoning",
                                systemIcon: "square.stack.3d.up.fill",
                                palette: .purple
                            )
                            NagramSettingsDivider()
                            NagramSettingsRowLabel(
                                title: "Liquid Glass & Motion",
                                subtitle: "Nagram Legacy Glass",
                                systemIcon: "sparkles",
                                palette: .teal
                            )
                        }

                        NagramGlassSection(header: "Data & Sandbox", footer: "Live preview using LiquidGlassSurface & NagramGlassSection.") {
                            NagramSettingsRowLabel(
                                title: "Shared Folders",
                                systemIcon: "folder.fill",
                                palette: .orange
                            )
                            NagramSettingsDivider()
                            NagramSettingsRowLabel(
                                title: "Storage Management",
                                subtitle: "133 MB",
                                systemIcon: "internaldrive.fill",
                                palette: .gray
                            )
                        }
                    }
                    .navigationTitle("Settings Preview")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {} label: {
                                Image(systemName: "chevron.backward")
                                    .font(.system(size: 15, weight: .semibold))
                                    .modifier(LiquidGlassNavBarIconChrome())
                            }
                            .buttonStyle(.plain)
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            LiquidGlassNavBarCapsuleGroup {
                                Button("Edit") {}
                                    .font(.system(size: 15, weight: .medium))
                                    .padding(.horizontal, 12)
                                Button {} label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 15, weight: .semibold))
                                        .padding(.trailing, 10)
                                }
                            }
                        }
                    }
                }
                .modifier(LiquidGlassSheetChrome())
                .presentationDetents([.large])
            }
            .onAppear {
                UIPreviewSnapshotRunner.scheduleCaptureIfNeeded()
            }
        }
    }
}

@MainActor
private enum UIPreviewSnapshotRunner {
    private static var scheduled = false

    static func scheduleCaptureIfNeeded() {
        guard !scheduled else { return }
        scheduled = true
        UIHotTweakStore.shared.reloadFromDisk()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            capture(style: .light, name: "preview-light.png")
            setStyle(.dark)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                capture(style: .dark, name: "preview-dark.png")
                print("UI_SLICE_PREVIEW_PASS light=preview-light.png dark=preview-dark.png")
                exit(0)
            }
        }
    }

    private static func setStyle(_ style: UIUserInterfaceStyle) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }

    private static func capture(style: UIUserInterfaceStyle, name: String) {
        setStyle(style)
        let outDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ui-preview", isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: { !$0.isHidden }) else { return }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        if let data = image.pngData() {
            try? data.write(to: outDir.appendingPathComponent(name))
        }
    }
}
'''


def run(cmd, **kw):
    return subprocess.check_output(cmd, text=True, stderr=subprocess.STDOUT, **kw)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--source-only', action='store_true')
    parser.add_argument('--tweaks', default='', help='Optional path to ui-tweaks.json')
    parser.add_argument('--out', default=str(ROOT / 'build/ui-preview'))
    args = parser.parse_args()

    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    host_swift = out / 'UIPreviewHost.swift'
    host_swift.write_text(PREVIEW_HOST_SWIFT)
    print(f'UI_PREVIEW_HOST_GENERATED bytes={host_swift.stat().st_size}')

    if args.source_only:
        print('UI_SLICE_PREVIEW_SOURCE_ONLY')
        return

    if sys.platform != 'darwin':
        raise SystemExit('UI_SLICE_PREVIEW_REQUIRES_MACOS')

    app = out / 'UIPreview.app'
    app.mkdir(exist_ok=True)
    sdk = run(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path']).strip()
    sources = [
        SUPPORT / 'LiquidGlassSurface.swift',
        SUPPORT / 'LiquidGlassPopoverMenu.swift',
        host_swift,
    ]
    cmd = [
        'xcrun', '--sdk', 'iphonesimulator', 'swiftc',
        '-swift-version', '5',
        '-sdk', sdk,
        '-target', f'{platform.machine()}-apple-ios16.0-simulator',
        '-parse-as-library',
        *map(str, sources),
        '-o', str(app / 'UIPreview'),
    ]
    proc = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (out / 'compile.log').write_text(proc.stdout)
    print(proc.stdout, flush=True)
    if proc.returncode != 0:
        raise SystemExit('UI_SLICE_PREVIEW_COMPILE_FAILED')

    info = {
        'CFBundleIdentifier': 'com.minismod.ui.preview',
        'CFBundleExecutable': 'UIPreview',
        'CFBundleName': 'UIPreview',
        'CFBundlePackageType': 'APPL',
        'CFBundleVersion': '1',
        'CFBundleShortVersionString': '1',
        'LSRequiresIPhoneOS': True,
        'MinimumOSVersion': '16.0',
        'UIDeviceFamily': [1],
        'UILaunchScreen': {},
    }
    (app / 'Info.plist').write_bytes(plistlib.dumps(info))
    run(['codesign', '--force', '--sign', '-', str(app)])

    devices = json.loads(run(['xcrun', 'simctl', 'list', 'devices', 'available', '-j']))['devices']
    choices = [d for ds in devices.values() for d in ds if 'iPhone' in d['name'] and d.get('isAvailable')]
    assert choices, 'No available iPhone simulator'
    device = next((d for d in choices if d['state'] == 'Booted'), choices[0])
    uid = device['udid']
    if device['state'] != 'Booted':
        run(['xcrun', 'simctl', 'boot', uid])
    run(['xcrun', 'simctl', 'bootstatus', uid, '-b'])
    run(['xcrun', 'simctl', 'install', uid, str(app)])

    container = pathlib.Path(run(['xcrun', 'simctl', 'get_app_container', uid, info['CFBundleIdentifier'], 'data']).strip())
    sim_tmp = container / 'tmp/ui-preview'
    if sim_tmp.exists():
        shutil.rmtree(sim_tmp)

    env = os.environ.copy()
    if args.tweaks:
        tweaks_src = pathlib.Path(args.tweaks).resolve()
        tweaks_dst = container / 'tmp/ui-tweaks.json'
        tweaks_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(tweaks_src, tweaks_dst)
        env['SIMCTL_CHILD_MINIS_UI_TWEAKS_PATH'] = str(tweaks_dst)

    launch = subprocess.run(
        ['xcrun', 'simctl', 'launch', '--console-pty', uid, info['CFBundleIdentifier']],
        env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180,
    )
    (out / 'launch.log').write_text(launch.stdout)
    print(launch.stdout, flush=True)
    assert 'UI_SLICE_PREVIEW_PASS' in launch.stdout

    for p in sim_tmp.glob('*.png'):
        shutil.copy2(p, out / p.name)
    print('UI_SLICE_PREVIEW_ARTIFACTS', sorted(p.name for p in out.glob('*.png')))


if __name__ == '__main__':
    main()
