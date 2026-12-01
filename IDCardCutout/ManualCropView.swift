import SwiftUI
import UIKit

/// 手动框选视图：四个可拖拽角点 + 倾斜角度滑块。
/// 角度已经烘焙进 corners，确认后服务层直接使用，无需再感知角度。
struct ManualCropView: View {
    let image: UIImage
    @Binding var corners: CardCorners
    let onConfirm: () -> Void

    @State private var angle: Double = 0
    /// 滑块开始拖动前的角点，避免反复滑动累积误差
    @State private var rotationBase: CardCorners?

    private var aspect: CGFloat {
        image.size.height > 0 ? image.size.width / image.size.height : 1
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("手动框选证件")
                    .font(.headline)
                Text("拖动四个圆点到证件四角；证件倾斜时用滑块旋转选区，黄色区域就是将被抠出的部分。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            CropCanvas(image: image, corners: $corners)
                .frame(maxWidth: .infinity, minHeight: 340, maxHeight: 400)
                .background(Color.black.opacity(0.9))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.4), lineWidth: 1)
                }

            VStack(spacing: 6) {
                HStack {
                    Text("倾斜角度")
                        .font(.subheadline)
                    Spacer()
                    Text(String(format: "%+.0f°", angle))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.blue)
                }
                Slider(value: $angle, in: -35...35, step: 1)
                    .onChange(of: angle) { newAngle in
                        applyRotation(newAngle)
                    }
                HStack {
                    Text("-35°")
                    Spacer()
                    Button("角度归零") {
                        angle = 0
                        rotationBase = nil
                        corners = currentBase
                    }
                    .font(.caption)
                    Spacer()
                    Text("+35°")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

            // 实时诊断：让用户（也让我）能确认角点确实在变化
            VStack(alignment: .leading, spacing: 2) {
                Text("当前选区（0~1）")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(String(
                    format: "左上 %.2f,%.2f   右上 %.2f,%.2f   右下 %.2f,%.2f   左下 %.2f,%.2f",
                    corners.topLeft.x, corners.topLeft.y,
                    corners.topRight.x, corners.topRight.y,
                    corners.bottomRight.x, corners.bottomRight.y,
                    corners.bottomLeft.x, corners.bottomLeft.y
                ))
                .font(.caption2.monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                Button {
                    angle = 0
                    rotationBase = nil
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

    private var currentBase: CardCorners {
        rotationBase ?? corners
    }

    private func applyRotation(_ newAngle: Double) {
        if rotationBase == nil { rotationBase = corners }
        corners = Self.rotated(rotationBase!, by: newAngle, aspect: aspect)
    }

    /// 绕选区中心按像素比例旋转四角，保证归一化坐标下的旋转不失真。
    static func rotated(_ c: CardCorners, by degrees: Double, aspect: CGFloat) -> CardCorners {
        guard degrees != 0 else { return c }
        let rad = degrees * .pi / 180
        let co = cos(rad), si = sin(rad)
        func turn(_ p: CGPoint) -> CGPoint {
            let px = (p.x - 0.5) * aspect
            let py = p.y - 0.5
            return CGPoint(x: (px * co - py * si) / aspect + 0.5,
                           y: px * si + py * co + 0.5)
        }
        return CardCorners(
            topLeft: turn(c.topLeft),
            topRight: turn(c.topRight),
            bottomRight: turn(c.bottomRight),
            bottomLeft: turn(c.bottomLeft)
        )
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
        isUserInteractionEnabled = true
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        addSubview(imageView)

        fillLayer.fillColor = UIColor.yellow.withAlphaComponent(0.28).cgColor
        fillLayer.strokeColor = UIColor.clear.cgColor
        layer.addSublayer(fillLayer)

        lineLayer.fillColor = UIColor.clear.cgColor
        lineLayer.strokeColor = UIColor.yellow.cgColor
        lineLayer.lineWidth = 4
        layer.addSublayer(lineLayer)

        let labels = ["1", "2", "3", "4"]
        for i in 0..<4 {
            let handle = UIView()
            handle.backgroundColor = UIColor.systemBlue
            handle.layer.cornerRadius = 22
            handle.layer.borderWidth = 3
            handle.layer.borderColor = UIColor.white.cgColor
            handle.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
            handle.isUserInteractionEnabled = true

            let label = UILabel(frame: handle.bounds)
            label.text = labels[i]
            label.textColor = .white
            label.font = .boldSystemFont(ofSize: 16)
            label.textAlignment = .center
            handle.addSubview(label)

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.minimumNumberOfTouches = 1
            handle.addGestureRecognizer(pan)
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

        // location(in: self) 与 imageRect 同属本视图坐标系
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
