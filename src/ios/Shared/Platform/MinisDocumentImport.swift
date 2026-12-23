import SwiftUI
import UniformTypeIdentifiers
#if MINIS_SIDELOAD && os(iOS)
import UIKit

/// Only for the explicitly opted-in *file* imports below. Folder pickers
/// must keep their security-scoped URL and must never use this adapter.
private struct SideloadDocumentImport: UIViewControllerRepresentable {
    @Binding var presented: Bool
    let types: [UTType]
    let multiple: Bool
    let completion: (Result<[URL], Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = multiple
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {
        context.coordinator.parent = self
    }
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var parent: SideloadDocumentImport
        private var finished = false
        init(_ parent: SideloadDocumentImport) { self.parent = parent }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            guard !finished else { return }
            finished = true
            parent.presented = false
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !finished else { return }
            finished = true
            parent.presented = false
            if !urls.isEmpty { parent.completion(.success(urls)) }
        }
    }
}
#endif

extension View {
    @ViewBuilder
    func minisFileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType],
                           allowsMultipleSelection: Bool,
                           onCompletion: @escaping (Result<[URL], Error>) -> Void) -> some View {
        #if MINIS_SIDELOAD && os(iOS)
        self.sheet(isPresented: isPresented) {
            SideloadDocumentImport(presented: isPresented, types: allowedContentTypes,
                                   multiple: allowsMultipleSelection, completion: onCompletion)
        }
        #else
        self.fileImporter(isPresented: isPresented, allowedContentTypes: allowedContentTypes,
                          allowsMultipleSelection: allowsMultipleSelection, onCompletion: onCompletion)
        #endif
    }

    @ViewBuilder
    func minisFileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType],
                           onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View {
        #if MINIS_SIDELOAD && os(iOS)
        self.minisFileImporter(isPresented: isPresented, allowedContentTypes: allowedContentTypes,
                               allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { onCompletion(.success(url)) }
            case .failure(let error): onCompletion(.failure(error))
            }
        }
        #else
        self.fileImporter(isPresented: isPresented, allowedContentTypes: allowedContentTypes,
                          onCompletion: onCompletion)
        #endif
    }
}
