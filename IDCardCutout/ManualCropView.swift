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

    var body: some View {
        VStack(spacing: 12) {
            Text("拖动四个蓝点，让框紧贴证件四角")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            GeometryReader { geo in
                let box = geo.frame(in: .local)
                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()

                    // 四边形边框
                    Path { path in
                        let tl = point(for: .topLeft, in: box)
                        let tr = point(for: .topRight, in: box)
                        let br = point(for: .bottomRight, in: box)
                        let bl = point(for: .bottomLeft, in: box)
                        path.move(to: tl)
                        path.addLine(to: tr)
                        path.addLine(to: br)
                        path.addLine(to: bl)
                        path.closeSubpath()
                    }
                    .stroke(Color.yellow, lineWidth: 3)

                    // 四个可拖拽角点
                    handle(for: .topLeft, in: box)
                    handle(for: .topRight, in: box)
                    handle(for: .bottomRight, in: box)
                    handle(for: .bottomLeft, in: box)
                }
                .onAppear {
                    let fit = fittedImageRect(in: box)
                    imageRect = fit
                    topLeft = toScreen(corners.topLeft, in: fit)
                    topRight = toScreen(corners.topRight, in: fit)
                    bottomRight = toScreen(corners.bottomRight, in: fit)
                    bottomLeft = toScreen(corners.bottomLeft, in: fit)
                }
            }
            .background(Color.black.opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 12))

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
        .padding()
    }

    private enum Corner { case topLeft, topRight, bottomRight, bottomLeft }

    private func fittedImageRect(in box: CGRect) -> CGRect {
        let iw = image.size.width
        let ih = image.size.height
        guard iw > 0, ih > 0 else { return box }
        let scale = min(box.width / iw, box.height / ih)
        let w = iw * scale
        let h = ih * scale
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }

    private func toScreen(_ normalized: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + normalized.x * rect.width,
                y: rect.minY + normalized.y * rect.height)
    }

    private func point(for corner: Corner, in box: CGRect) -> CGPoint {
        let fit = imageRect == .zero ? fittedImageRect(in: box) : imageRect
        switch corner {
        case .topLeft: return fit.contains(topLeft) ? topLeft : toScreen(corners.topLeft, in: fit)
        case .topRight: return fit.contains(topRight) ? topRight : toScreen(corners.topRight, in: fit)
        case .bottomRight: return fit.contains(bottomRight) ? bottomRight : toScreen(corners.bottomRight, in: fit)
        case .bottomLeft: return fit.contains(bottomLeft) ? bottomLeft : toScreen(corners.bottomLeft, in: fit)
        }
    }

    @ViewBuilder
    private func handle(for corner: Corner, in box: CGRect) -> some View {
        let fit = imageRect == .zero ? fittedImageRect(in: box) : imageRect
        let position = point(for: corner, in: box)
        Circle()
            .fill(Color.blue)
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .frame(width: 32, height: 32)
            .position(position)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let x = min(max((value.location.x - fit.minX) / fit.width, 0), 1)
                        let y = min(max((value.location.y - fit.minY) / fit.height, 0), 1)
                        switch corner {
                        case .topLeft: topLeft = value.location; corners.topLeft = CGPoint(x: x, y: y)
                        case .topRight: topRight = value.location; corners.topRight = CGPoint(x: x, y: y)
                        case .bottomRight: bottomRight = value.location; corners.bottomRight = CGPoint(x: x, y: y)
                        case .bottomLeft: bottomLeft = value.location; corners.bottomLeft = CGPoint(x: x, y: y)
                        }
                    }
            )
    }

    private func commitCorners() {
        corners.topLeft = normalized(topLeft)
        corners.topRight = normalized(topRight)
        corners.bottomRight = normalized(bottomRight)
        corners.bottomLeft = normalized(bottomLeft)
    }

    private func normalized(_ point: CGPoint) -> CGPoint {
        let fit = imageRect
        guard fit.width > 0, fit.height > 0 else { return point }
        return CGPoint(
            x: min(max((point.x - fit.minX) / fit.width, 0), 1),
            y: min(max((point.y - fit.minY) / fit.height, 0), 1)
        )
    }
}
