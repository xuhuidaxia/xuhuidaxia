import SwiftUI

/// 手动框选视图：用户拖动四个角点对准证件，四角归一化坐标存回 corners。
struct ManualCropView: View {
    let image: UIImage
    @Binding var corners: CardCorners
    let onConfirm: () -> Void

    @State private var topLeft = CGPoint.zero
    @State private var topRight = CGPoint.zero
    @State private var bottomRight = CGPoint.zero
    @State private var bottomLeft = CGPoint.zero
    @State private var imageRect: CGRect = .zero

    /// 命名坐标空间：让 DragGesture 的 location 与图片显示区域使用同一坐标系。
    private let spaceName = "ManualCropArea"

    private enum Corner {
        case topLeft, topRight, bottomRight, bottomLeft
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("拖动四个蓝点，让框紧贴证件四角")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            GeometryReader { geo in
                let box = CGRect(origin: .zero, size: geo.size)
                let fit = fittedImageRect(in: box)

                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()

                    Path { path in
                        path.move(to: topLeft)
                        path.addLine(to: topRight)
                        path.addLine(to: bottomRight)
                        path.addLine(to: bottomLeft)
                        path.closeSubpath()
                    }
                    .stroke(Color.yellow, lineWidth: 3)

                    handle(.topLeft, point: $topLeft, fit: fit)
                    handle(.topRight, point: $topRight, fit: fit)
                    handle(.bottomRight, point: $bottomRight, fit: fit)
                    handle(.bottomLeft, point: $bottomLeft, fit: fit)
                }
                .coordinateSpace(name: spaceName)
                .onAppear {
                    sync(from: corners, fit: fit)
                }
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

    /// 用归一化坐标刷新四个角的屏幕位置。
    private func sync(from corners: CardCorners, fit: CGRect) {
        guard fit.width > 0, fit.height > 0 else { return }
        imageRect = fit
        topLeft = toScreen(corners.topLeft, in: fit)
        topRight = toScreen(corners.topRight, in: fit)
        bottomRight = toScreen(corners.bottomRight, in: fit)
        bottomLeft = toScreen(corners.bottomLeft, in: fit)
    }

    /// 图片按 scaledToFit 居中显示后，实际占据的矩形区域。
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

    @ViewBuilder
    private func handle(_ corner: Corner, point: Binding<CGPoint>, fit: CGRect) -> some View {
        Circle()
            .fill(Color.blue)
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .frame(width: 32, height: 32)
            .position(point.wrappedValue)
            .gesture(
                DragGesture(coordinateSpace: .named(spaceName))
                    .onChanged { value in
                        // value.location 现在相对于命名坐标空间（即图片显示区域），
                        // 与 fit 的坐标系完全一致。
                        let clamped = CGPoint(
                            x: min(max(value.location.x, fit.minX), fit.maxX),
                            y: min(max(value.location.y, fit.minY), fit.maxY)
                        )
                        point.wrappedValue = clamped
                        let norm = normalize(clamped, in: fit)
                        switch corner {
                        case .topLeft: corners.topLeft = norm
                        case .topRight: corners.topRight = norm
                        case .bottomRight: corners.bottomRight = norm
                        case .bottomLeft: corners.bottomLeft = norm
                        }
                    }
            )
    }

    private func commitCorners() {
        guard imageRect.width > 0, imageRect.height > 0 else { return }
        corners.topLeft = normalize(topLeft, in: imageRect)
        corners.topRight = normalize(topRight, in: imageRect)
        corners.bottomRight = normalize(bottomRight, in: imageRect)
        corners.bottomLeft = normalize(bottomLeft, in: imageRect)
    }
}
