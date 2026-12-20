import UIKit

/// Never ask the host to dismiss during the extension's presentation.
/// Storage is the handoff; redirect is best effort, not required for delivery.
class ShareViewController: UIViewController {
    private var started = false
    /// Longest time spent loading the shared items.
    private static let processingLimit: TimeInterval = 8
    /// Set by `finish`; every later call is ignored.
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started, !finished else { return }
        started = true
        NSLog("[ShareExt] appeared — starting processing")

        Task { @MainActor in
            let vm = ShareViewModel()
            let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
            NSLog("[ShareExt] inputItems count: %d", items.count)

            let timedOut = await processWithLimit(vm, items)
            if timedOut {
                NSLog("[ShareExt] processing exceeded %.0fs — continuing with what was loaded", Self.processingLimit)
                vm.finalizeItems()
            }

            let saved = vm.save()
            NSLog("[ShareExt] save() returned: %@ (%d items)", saved ? "true" : "false", vm.itemCount)

            finish(ShareItemRules.finish(savedItemCount: saved ? vm.itemCount : 0))
        }
    }

    /// Runs the item processing, giving up waiting after `processingLimit`.
    /// Returns true when the limit was hit. The load that is still suspended
    /// is left alone: the extension process ends with the request.
    private func processWithLimit(_ vm: ShareViewModel, _ items: [NSExtensionItem]) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            var resumed = false   // main actor only
            Task { @MainActor in
                await vm.processExtensionItems(items)
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: false)
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(Self.processingLimit * 1_000_000_000))
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: true)
            }
        }
    }

    /// The only place the request is ended.
    private func finish(_ how: ShareItemRules.Finish) {
        guard !finished else { return }
        finished = true
        switch how {
        case .cancel:
            NSLog("[ShareExt] nothing to hand over — cancelling request")
            extensionContext?.cancelRequest(withError: NSError(
                domain: "com.minismod.ShareExtension", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Nothing in this share could be read."]))
        case .completeThenOpenApp:
            // Resolve before detachment; never retain the extension controller
            // in the completion. iOS may suspend us as soon as we return.
            let application = redirectApplication()
            NSLog("[ShareExt] completing saved request")
            extensionContext?.completeRequest(returningItems: []) { expired in
                guard !expired, let application else { return }
                if Thread.isMainThread {
                    MainActor.assumeIsolated { Self.redirect(application) }
                } else {
                    DispatchQueue.main.async { Self.redirect(application) }
                }
            }
        }
    }

    // MARK: - Redirect to main app

    private func redirectApplication() -> UIApplication? {
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication { return application }
            responder = current.next
        }
        NSLog("[ShareExt] no application; pending manual pickup")
        return nil
    }

    private static func redirect(_ application: UIApplication) {
        guard let url = URL(string: "minismod://share") else { return }
        NSLog("[ShareExt] requesting redirect after completion")
        if #available(iOS 18.0, *) {
            application.open(url, options: [:]) { success in
                NSLog("[ShareExt] open reported: %@", success ? "true" : "false")
            }
        } else {
            application.perform(sel_registerName("openURL:"), with: url)
        }
    }
}
