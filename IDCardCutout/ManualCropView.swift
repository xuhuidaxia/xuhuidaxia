import SwiftUI

/// 手动框选视图：拖动四个蓝点对准证件四角。
/// 采用「位移增量（translation）」更新位置，不依赖坐标系，拖动稳定跟手。
struct ManualCropView: View {
    let image: UIImage
    @Binding var corners: CardCorners
    let onConfirm: () -> Void

    private enum Corner: Equatable {
        case topLeft, topRight, bottomRight, bottomLeft
    }

    private struct CornerPoints {
        var topLeft = CGPoint.zero
        var topRight = CGPoint.zero
        var bottomRight = CGPoint.zero
        var bottomLeft = CGPoint.zero

        func value(for corner: Corner) -> CGPoint {
            switch corner {
            case .topLeft: return topLeft
            case .topRight: return topRight
            case .bottomRight: return bottomRight
            case .bottomLeft: return bottomLeft
            }
        }

        mutating func set(_ point: CGPoint, for corner: Corner) {
            switch corner {
            case .topLeft: topLeft = point
            case .topRight: topRight = point
            case .bottomRight: bottomRight = point
            case .bottomLeft: bottomLeft = point
            }
        }
    }

    @State private var points = CornerPoints()
    @State private var imageRect: CGRect = .zero
    /// 当前正在拖动的角，以及它开始拖动时的位置（增量方案的基准）。
    @State private var draggingCorner: Corner?
    @State private var dragOrigin: CGPoint = .zero

    var body: some View {
        VStack(spacing: 12) {
            Text("按住并拖动四个蓝点，让黄色框紧贴证件四角")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            GeometryReader { geo in
                let box = CGRect(origin: .zero, size: geo.size)
                let fit = fittedImageRect(in: box)

                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()

                    // 半透明填充，直观看到将保留的区域
                    Path { path in
                        path.move(to: displayPoint(.topLeft, fit: fit))
                        path.addLine(to: displayPoint(.topRight, fit: fit))
                        path.addLine(to: displayPoint(.bottomRight, fit: fit))
                        path.addLine(to: displayPoint(.bottomLeft, fit: fit))
                        path.closeSubpath()
                    }
                    .fill(Color.yellow.opacity(0.18))

                    Path { path in
                        path.move(to: displayPoint(.topLeft, fit: fit))
                        path.addLine(to: displayPoint(.topRight, fit: fit))
                        path.addLine(to: displayPoint(.bottomRight, fit: fit))
                        path.addLine(to: displayPoint(.bottomLeft, fit: fit))
                        path.closeSubpath()
                    }
                    .stroke(Color.yellow, lineWidth: 3)

                    handle(.topLeft, fit: fit)
                    handle(.topRight, fit: fit)
                    handle(.bottomRight, fit: fit)
                    handle(.bottomLeft, fit: fit)
                }
                .onAppear { sync(from: corners, fit: fit) }
                .onChange(of: geo.size) { newSize in
                    let newFit = fittedImageRect(in: CGRect(origin: .zero, size: newSize))
                    sync(from: corners, fit: newFit)
                }
            }
            .background(Color.black.opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 12) {
                Button {
                    corners = CardCorners()
                    points = CornerPoints()
                    sync(from: corners, fit: imageRect)
                } label: {
                    Label("重置", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    commitCorners()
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

    /// 显示的角点位置：优先用已保存的位置，未初始化时按归一化坐标实时计算。
    private func displayPoint(_ corner: Corner, fit: CGRect) -> CGPoint {
        let stored = points.value(for: corner)
        if stored != .zero { return stored }
        return toScreen(normalizedValue(corner), in: fit)
    }

    private func normalizedValue(_ corner: Corner) -> CGPoint {
        switch corner {
        case .topLeft: return corners.topLeft
        case .topRight: return corners.topRight
        case .bottomRight: return corners.bottomRight
        case .bottomLeft: return corners.bottomLeft
        }
    }

    @ViewBuilder
    private func handle(_ corner: Corner, fit: CGRect) -> some View {
        let position = displayPoint(corner, fit: fit)
        Circle()
            .fill(Color.blue)
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .frame(width: 30, height: 30)
            // 扩大可点击区域，避免手指点不准
            .contentShape(Rectangle().size(CGSize(width: 56, height: 56)))
            .position(position)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if draggingCorner != corner {
                            draggingCorner = corner
                            // 用当前显示位置作为基准，translation 作为增量
                            dragOrigin = position
                        }
                        let moved = CGPoint(
                            x: dragOrigin.x + value.translation.width,
                            y: dragOrigin.y + value.translation.height
                        )
                        let clamped = CGPoint(
                            x: min(max(moved.x, fit.minX), fit.maxX),
                            y: min(max(moved.y, fit.minY), fit.maxY)
                        )
                        points.set(clamped, for: corner)
                        let norm = normalize(clamped, in: fit)
                        apply(norm, to: corner)
                    }
                    .onEnded { _ in
                        draggingCorner = nil
                    }
            )
    }

    private func apply(_ point: CGPoint, to corner: Corner) {
        switch corner {
        case .topLeft: corners.topLeft = point
        case .topRight: corners.topRight = point
        case .bottomRight: corners.bottomRight = point
        case .bottomLeft: corners.bottomLeft = point
        }
    }

    /// 用归一化坐标刷新四个角的屏幕位置。
    private func sync(from corners: CardCorners, fit: CGRect) {
        guard fit.width > 0, fit.height > 0 else { return }
        imageRect = fit
        // 拖动中不重置，避免打断手势
        if draggingCorner != nil { return }
        points.topLeft = toScreen(corners.topLeft, in: fit)
        points.topRight = toScreen(corners.topRight, in: fit)
        points.bottomRight = toScreen(corners.bottomRight, in: fit)
        points.bottomLeft = toScreen(corners.bottomLeft, in: fit)
    }

    private func fittedImageRect(in box: CGRect) -> CGRect {
        let iw = image.size.width
        let ih = image.size.height
        guard iw > 0, ih > 0, box.width > 0, box.height > 0 else { return box }
        let scale = min(box.width / iw, box.height / ih)
        let w = iw * scale
        let h = ih * scale
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }

    private func toScreen(_ normalized: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + normalized.x * rect.width,
                y: rect.minY + normalized.y * rect.height)
    }

    private func normalize(_ point: CGPoint, in rect: CGRect) -> CGPoint {
        guard rect.width > 0, rect.height > 0 else { return .zero }
        return CGPoint(
            x: min(max((point.x - rect.minX) / rect.width, 0), 1),
            y: min(max((point.y - rect.minY) / rect.height, 0), 1)
        )
    }

    private func commitCorners() {
        guard imageRect.width > 0, imageRect.height > 0 else { return }
        corners.topLeft = normalize(displayPoint(.topLeft, fit: imageRect), in: imageRect)
        corners.topRight = normalize(displayPoint(.topRight, fit: imageRect), in: imageRect)
        corners.bottomRight = normalize(displayPoint(.bottomRight, fit: imageRect), in: imageRect)
        corners.bottomLeft = normalize(displayPoint(.bottomLeft, fit: imageRect), in: imageRect)
    }
}
