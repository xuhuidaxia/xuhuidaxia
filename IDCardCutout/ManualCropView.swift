import SwiftUI
import UIKit

/// 手动框选视图（SwiftUI 外壳）。
/// 画布用 UIKit 原生 UIPanGestureRecognizer 实现，坐标系统一、拖动稳定可靠。
struct ManualCropView: View {
    let image: UIImage
    @Binding var corners: CardCorners
    let onConfirm: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("按住并拖动四个蓝点，让黄色框紧贴证件四角；倾斜的证件直接顺着边拖即可。")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            CropCanvas(image: image, corners: $corners)
                .frame(maxWidth: .infinity, minHeight: 320)
                .background(Color.black.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 12) {
                Button {
                    corners = CardCorners()
                } label: {
                    Label("重置", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    onConfirm()
                } label: {
                    Label("按此区域抠图", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding()
    }
}

// MARK: - UIViewRepresentable bridge

private struct CropCanvas: UIViewRepresentable {
    let image: UIImage
    @Binding var corners: CardCorners

    func makeUIView(context: Context) -> CropCanvasView {
        let view = CropCanvasView()
        view.image = image
        view.corners = corners
        view.onCornersChanged = { newCorners in
            corners = newCorners
        }
        return view
    }

    func updateUIView(_ uiView: CropCanvasView, context: Context) {
        uiView.image = image
        // 同步外部变化（如「重置」按钮）。拖动时回写的就是当前值，位置一致不会跳。
        uiView.corners = corners
    }
}

// MARK: - UIKit canvas

private enum Corner: Int {
    case topLeft = 0, topRight, bottomRight, bottomLeft
}

private final class CropCanvasView: UIView {

    var image: UIImage? {
        didSet { setNeedsLayout() }
    }

    var corners: CardCorners = CardCorners() {
        didSet { setNeedsLayout() }
    }

    var onCornersChanged: ((CardCorners) -> Void)?

    private let imageView = UIImageView()
    private let fillLayer = CAShapeLayer()
    private let lineLayer = CAShapeLayer()
    private var handles: [UIView] = []
    private var imageRect: CGRect = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        addSubview(imageView)

        fillLayer.fillColor = UIColor.yellow.withAlphaComponent(0.18).cgColor
        fillLayer.strokeColor = UIColor.clear.cgColor
        layer.addSublayer(fillLayer)

        lineLayer.fillColor = UIColor.clear.cgColor
        lineLayer.strokeColor = UIColor.yellow.cgColor
        lineLayer.lineWidth = 3
        layer.addSublayer(lineLayer)

        for i in 0..<4 {
            let handle = UIView()
            handle.backgroundColor = UIColor.systemBlue
            handle.layer.cornerRadius = 13
            handle.layer.borderWidth = 2
            handle.layer.borderColor = UIColor.white.cgColor
            handle.frame = CGRect(x: 0, y: 0, width: 26, height: 26)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            handle.addGestureRecognizer(pan)
            handle.isUserInteractionEnabled = true
            addSubview(handle)
            handles.append(handle)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let img = image, bounds.width > 0, bounds.height > 0 else { return }

        imageView.image = img
        imageView.frame = bounds

        let scale = min(bounds.width / img.size.width, bounds.height / img.size.height)
        let w = img.size.width * scale
        let h = img.size.height * scale
        imageRect = CGRect(
            x: (bounds.width - w) / 2,
            y: (bounds.height - h) / 2,
            width: w,
            height: h
        )

        fillLayer.frame = bounds
        lineLayer.frame = bounds

        for (i, handle) in handles.enumerated() {
            let c = normalized(for: Corner(rawValue: i)!)
            handle.center = screenPoint(c)
        }
        updateShape()
    }

    private func normalized(for corner: Corner) -> CGPoint {
        switch corner {
        case .topLeft: return corners.topLeft
        case .topRight: return corners.topRight
        case .bottomRight: return corners.bottomRight
        case .bottomLeft: return corners.bottomLeft
        }
    }

    private func setNormalized(_ point: CGPoint, for corner: Corner) {
        switch corner {
        case .topLeft: corners.topLeft = point
        case .topRight: corners.topRight = point
        case .bottomRight: corners.bottomRight = point
        case .bottomLeft: corners.bottomLeft = point
        }
    }

    private func screenPoint(_ normalized: CGPoint) -> CGPoint {
        CGPoint(
            x: imageRect.minX + normalized.x * imageRect.width,
            y: imageRect.minY + normalized.y * imageRect.height
        )
    }

    private func updateShape() {
        let points = [Corner.topLeft, .topRight, .bottomRight, .bottomLeft]
            .map { screenPoint(normalized(for: $0)) }
        let path = UIBezierPath()
        path.move(to: points[0])
        for p in points.dropFirst() { path.addLine(to: p) }
        path.close()
        fillLayer.path = path.cgPath
        lineLayer.path = path.cgPath
    }

    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        guard let view = pan.view,
              let index = handles.firstIndex(of: view),
              let corner = Corner(rawValue: index),
              imageRect.width > 0, imageRect.height > 0 else { return }

        // location(in: self) 与 imageRect 同属本视图坐标系，绝对可靠
        let location = pan.location(in: self)
        let clamped = CGPoint(
            x: min(max(location.x, imageRect.minX), imageRect.maxX),
            y: min(max(location.y, imageRect.minY), imageRect.maxY)
        )
        let normalizedPoint = CGPoint(
            x: (clamped.x - imageRect.minX) / imageRect.width,
            y: (clamped.y - imageRect.minY) / imageRect.height
        )

        setNormalized(normalizedPoint, for: corner)
        view.center = clamped
        updateShape()
        onCornersChanged?(corners)
    }
}
