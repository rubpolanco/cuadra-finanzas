import SwiftUI
import VisionKit
import AVFoundation

/// The system document camera. It feeds the same scan and attach path as the photo picker.
struct DocumentCamera: UIViewControllerRepresentable {
    let onImage: (Data) -> Void
    let onCancel: () -> Void
    let onError: () -> Void

    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }
    /// True when the user (or a profile) has turned the camera off for Cuadra.
    static var denied: Bool { [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentCamera
        init(_ parent: DocumentCamera) { self.parent = parent }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            // One receipt is one photo: the first page.
            guard scan.pageCount > 0, let data = scan.imageOfPage(at: 0).jpegData(compressionQuality: 0.9) else { parent.onError(); return }
            parent.onImage(data)
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.onCancel() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { parent.onError() }
    }
}
