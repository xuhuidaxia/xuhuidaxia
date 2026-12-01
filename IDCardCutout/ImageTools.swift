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
        case .noPermission: return "没有相册写入权限，请到「设置 > 隐私与安全性 > 照片」中允许本 App 写入照片。"
        case .failed(let detail): return "保存失败：\(detail)"
        }
    }
}

enum PhotoSaver {
    static func save(_ image: UIImage) async throws {
        guard let data = image.pngData() else { throw PhotoSaveError.noPNGData }

        // 先检查已有权限，已授权就直接保存，避免重复弹权限请求。
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            status = await withCheckedContinuation { continuation in
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
                    continuation.resume(returning: newStatus)
                }
            }
        }
        guard status == .authorized || status == .limited else {
            throw PhotoSaveError.noPermission
        }

        // 使用带回调的 performChanges，明确拿到成功/失败结果，
        // 避免 async 变体在部分系统版本上不回调导致「点了没反应」。
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.uniformTypeIdentifier = UTType.png.identifier
                request.addResource(with: .photo, data: data, options: options)
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    let detail = error?.localizedDescription ?? "未知错误"
                    continuation.resume(throwing: PhotoSaveError.failed(detail))
                }
            })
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
