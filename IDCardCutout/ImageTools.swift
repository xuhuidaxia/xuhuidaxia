import SwiftUI
import Photos
import UIKit
import UniformTypeIdentifiers

// MARK: - Checkerboard

/// 透明棋盘格背景，用来直观显示抠图结果是否真的透明。
struct Checkerboard: View {
    var side: CGFloat = 14

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let columns = Int(ceil(size.width / side))
                let rows = Int(ceil(size.height / side))
                for row in 0..<rows {
                    for column in 0..<columns {
                        if (row + column) % 2 == 0 {
                            let rect = CGRect(x: CGFloat(column) * side,
                                              y: CGFloat(row) * side,
                                              width: side,
                                              height: side)
                            context.fill(Path(rect), with: .color(.gray.opacity(0.16)))
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Photo saving

enum PhotoSaveError: LocalizedError {
    case noPNGData
    case noPermission
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noPNGData: return "无法生成 PNG 图像。"
        case .noPermission: return "没有相册写入权限，请在系统设置中允许。"
        case .failed(let detail): return "保存失败：\(detail)"
        }
    }
}

enum PhotoSaver {
    static func save(_ image: UIImage) async throws {
        guard let data = image.pngData() else { throw PhotoSaveError.noPNGData }

        let status = await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                continuation.resume(returning: status)
            }
        }
        guard status == .authorized || status == .limited else {
            throw PhotoSaveError.noPermission
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.uniformTypeIdentifier = UTType.png.identifier
                request.addResource(with: .photo, data: data, options: options)
            }
        } catch {
            throw PhotoSaveError.failed(error.localizedDescription)
        }
    }
}

// MARK: - Camera

struct CameraPicker: UIViewControllerRepresentable {
    @Binding var selectedImage: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker

        init(_ parent: CameraPicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.selectedImage = info[.originalImage] as? UIImage
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Share

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        // 分享面板关闭后同步关掉 SwiftUI sheet，避免留下空白页卡住。
        controller.completionWithItemsHandler = { _, _, _, _ in
            dismiss()
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
