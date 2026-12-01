import Foundation
import UIKit
import Vision
import CoreImage
import CoreVideo

// MARK: - Errors

enum CutoutError: LocalizedError {
    case noCardFound
    case invalidImage
    case processingFailed(String)

    var errorDescription: String? {
        switch self {
        case .noCardFound:
            return "没有识别到证件。请让证件完整入镜、光线充足，并尽量让证件与背景有明显色差。"
        case .invalidImage:
            return "无法读取这张图片，请换一张试试。"
        case .processingFailed(let detail):
            return "处理失败：\(detail)"
        }
    }
}

// MARK: - Options / Result

struct CutoutOptions {
    /// 自动检测证件四个角并做透视拉正
    var straighten: Bool = false
}

/// 手动框选的四个角点，归一化坐标，原点在左上（与屏幕坐标系一致）。
struct CardCorners {
    var topLeft = CGPoint(x: 0.12, y: 0.28)
    var topRight = CGPoint(x: 0.88, y: 0.28)
    var bottomRight = CGPoint(x: 0.88, y: 0.72)
    var bottomLeft = CGPoint(x: 0.12, y: 0.72)
}

struct CutoutResult {
    let image: UIImage
    /// 自动识别失败，使用了画面中心的默认裁剪区域
    let usedFallback: Bool
}

// MARK: - Detected card

/// 四角坐标均为 Vision 归一化坐标（原点在左下角）。
struct DetectedCard {
    let topLeft: CGPoint
    let topRight: CGPoint
    let bottomRight: CGPoint
    let bottomLeft: CGPoint

    var normalizedArea: CGFloat {
        let width = (topRight.x - topLeft.x + bottomRight.x - bottomLeft.x) / 2
        let height = (bottomLeft.y - topLeft.y + bottomRight.y - topRight.y) / 2
        return max(0, width * height)
    }
}

private struct DetectionCandidate {
    let card: DetectedCard
    let score: CGFloat
}

// MARK: - Service

/// 完全在设备本地运行的证件抠图服务。
/// 多策略检测证件四角：多组参数的矩形检测 + 文档分割，按「面积、比例、置信度」打分取最优；
/// 全部失败时退化为画面中心裁剪，保证用户始终能拿到结果。
final class CardCutoutService {

    static let shared = CardCutoutService()

    private let ciContext = CIContext(options: nil)

    /// 身份证标准宽高比 85.6 : 53.98
    private let cardRatio: CGFloat = 85.6 / 53.98

    // MARK: Public

    /// 自检：返回抠图流水线每个环节的真实数据，方便定位「无法抠图」到底卡在哪一步。
    func diagnose(_ image: UIImage) -> String {
        guard let oriented = Self.normalizedCGImage(from: image) else {
            return "原图读取失败"
        }
        var lines: [String] = []
        let sizeText = String(oriented.width) + "x" + String(oriented.height)
        lines.append("原图尺寸：" + sizeText)

        // 自动检测到几组四角
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 1.10
        request.maximumAspectRatio = 2.60
        request.minimumSize = 0.02
        request.quadratureTolerance = 50
        request.maximumObservations = 12
        try? VNImageRequestHandler(cgImage: oriented, options: [:]).perform([request])
        let detectCount = request.results?.count ?? 0
        lines.append("自动检测矩形数：" + String(detectCount))

        let best = detectBestCard(in: oriented)
        lines.append("最佳检测结果：" + (best == nil ? "无" : "有"))

        // 用默认四角跑一次，看输出有没有透明背景
        let corners = CardCorners()
        let manual = cutout(image, manualCorners: corners, straighten: false)
        if let cg = manual.image.cgImage {
            let info = cg.alphaInfo
            let hasAlpha = (info == .premultipliedLast || info == .premultipliedFirst ||
                            info == .last || info == .first || info == .alphaOnly)
            let sizeText = String(cg.width) + "x" + String(cg.height)
            lines.append("默认四角输出：" + sizeText + "，透明通道：" + (hasAlpha ? "有" : "无"))
        } else {
            lines.append("默认四角输出：无 CGImage")
        }
        return lines.joined(separator: "\n")
    }

    func cutout(_ image: UIImage, options: CutoutOptions = CutoutOptions()) async throws -> CutoutResult {
        guard let oriented = Self.normalizedCGImage(from: image) else {
            throw CutoutError.invalidImage
        }

        let detected = detectBestCard(in: oriented)
        let usedFallback = detected == nil
        let card = detected ?? fallbackCard(in: oriented)
        return finishCutout(oriented, card: card, scale: image.scale,
                            straighten: options.straighten, usedFallback: usedFallback)
    }

    /// 手动框选模式：用户拖动四角对准证件，完全跳过自动识别。
    func cutout(_ image: UIImage, manualCorners: CardCorners, straighten: Bool) -> CutoutResult {
        guard let oriented = Self.normalizedCGImage(from: image) else {
            return CutoutResult(image: image, usedFallback: false)
        }
        // 屏幕坐标（原点左上，y 向下）→ Vision 坐标（原点左下，y 向上）
        let card = DetectedCard(
            topLeft: CGPoint(x: manualCorners.topLeft.x, y: 1 - manualCorners.topLeft.y),
            topRight: CGPoint(x: manualCorners.topRight.x, y: 1 - manualCorners.topRight.y),
            bottomRight: CGPoint(x: manualCorners.bottomRight.x, y: 1 - manualCorners.bottomRight.y),
            bottomLeft: CGPoint(x: manualCorners.bottomLeft.x, y: 1 - manualCorners.bottomLeft.y)
        )
        return finishCutout(oriented, card: card, scale: image.scale,
                            straighten: straighten, usedFallback: false)
    }

    private func finishCutout(_ oriented: CGImage, card: DetectedCard, scale: CGFloat,
                              straighten: Bool, usedFallback: Bool) -> CutoutResult {
        // 直接用多边形遮罩合成，不经过 Core Image。
        // 之前先用 CIGaussianBlur 做羽化，在部分设备上会让遮罩的 alpha 异常，
        // 导致合成结果整片不透明（看起来"没抠图"）。去掉后行为确定、可预期。
        guard let mask = polygonMask(for: card, in: oriented),
              let masked = oriented.masking(mask) else {
            return CutoutResult(image: UIImage(cgImage: oriented, scale: scale, orientation: .up),
                                usedFallback: true)
        }

        let finalImage: CGImage
        if straighten {
            finalImage = rectify(masked, using: card) ?? crop(toCardBounds: masked, card: card) ?? masked
        } else {
            finalImage = crop(toCardBounds: masked, card: card) ?? masked
        }

        return CutoutResult(
            image: UIImage(cgImage: finalImage, scale: scale, orientation: .up),
            usedFallback: usedFallback
        )
    }

    // MARK: Orientation

    private static func normalizedCGImage(from image: UIImage) -> CGImage? {
        if image.imageOrientation == .up { return image.cgImage }
        return UIGraphicsImageRenderer(size: image.size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }.cgImage
    }

    // MARK: Detection

    /// 多策略检测：矩形检测（3 组从紧到松的参数）+ 文档分割，按综合得分取最优。
    private func detectBestCard(in image: CGImage) -> DetectedCard? {
        var candidates: [DetectionCandidate] = []

        // 证件占画面比例、倾斜角度在不同照片里差异很大，用多组参数覆盖。
        let configs: [(minAspect: Float, maxAspect: Float, minSize: Float, tolerance: Float)] = [
            (1.40, 1.80, 0.04, 45),  // 身份证比例优先，尺寸与角度放宽
            (1.10, 2.60, 0.02, 50),  // 很宽松，证件较小时兜底
            (1.20, 2.30, 0.10, 30),  // 原始参数，证件较大且端正时最准
        ]

        for config in configs {
            let request = VNDetectRectanglesRequest()
            request.minimumAspectRatio = config.minAspect
            request.maximumAspectRatio = config.maxAspect
            request.minimumSize = config.minSize
            request.quadratureTolerance = config.tolerance
            request.maximumObservations = 12

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try? handler.perform([request])

            for observation in request.results ?? [] {
                let card = DetectedCard(topLeft: observation.topLeft,
                                        topRight: observation.topRight,
                                        bottomRight: observation.bottomRight,
                                        bottomLeft: observation.bottomLeft)
                candidates.append(DetectionCandidate(
                    card: card,
                    score: score(card, in: image, confidence: CGFloat(observation.confidence))
                ))
            }
        }

        // 文档分割作为补充，阈值大幅降低，避免在证件照片上漏检。
        let documentRequest = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([documentRequest])
        for observation in documentRequest.results ?? [] where observation.confidence > 0.15 {
            let card = DetectedCard(topLeft: observation.topLeft,
                                    topRight: observation.topRight,
                                    bottomRight: observation.bottomRight,
                                    bottomLeft: observation.bottomLeft)
            candidates.append(DetectionCandidate(
                card: card,
                score: score(card, in: image, confidence: CGFloat(observation.confidence))
            ))
        }

        return candidates.max { $0.score < $1.score }?.card
    }

    /// 综合评分：面积越大、越接近身份证比例、置信度越高，得分越高。
    private func score(_ card: DetectedCard, in image: CGImage, confidence: CGFloat) -> CGFloat {
        let area = card.normalizedArea
        guard area > 0.008 else { return 0 }

        let ratio = aspect(of: card, in: image)
        let deviation = ratio > 0 ? min(1, abs(ratio - cardRatio) / cardRatio) : 1
        let aspectFactor = max(0.25, 1 - deviation)

        return area * aspectFactor * (0.4 + 0.6 * confidence)
    }

    /// 用像素距离计算卡片宽高比（归一化坐标的 x/y 尺度不同，不能直接相除）。
    private func aspect(of card: DetectedCard, in image: CGImage) -> CGFloat {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot((a.x - b.x) * w, (a.y - b.y) * h)
        }
        let width = (distance(card.topLeft, card.topRight) + distance(card.bottomLeft, card.bottomRight)) / 2
        let height = (distance(card.topLeft, card.bottomLeft) + distance(card.topRight, card.bottomRight)) / 2
        return height > 0 ? width / height : 0
    }

    /// 自动识别全部失败时的兜底：取画面中心、按身份证比例的矩形，保证一定能出图。
    private func fallbackCard(in image: CGImage) -> DetectedCard {
        let imageAspect = CGFloat(image.width) / CGFloat(image.height)
        let widthRatio: CGFloat = 0.92
        let heightRatio = min(0.92, widthRatio * imageAspect / cardRatio)
        let x0 = (1 - widthRatio) / 2
        let y0 = (1 - heightRatio) / 2
        return DetectedCard(
            topLeft: CGPoint(x: x0, y: y0 + heightRatio),
            topRight: CGPoint(x: x0 + widthRatio, y: y0 + heightRatio),
            bottomRight: CGPoint(x: x0 + widthRatio, y: y0),
            bottomLeft: CGPoint(x: x0, y: y0)
        )
    }

    // MARK: Mask

    /// 按证件四角绘制白色多边形遮罩。
    /// Vision 坐标原点在左下，CGContext 绘制坐标原点也在左下，可直接换算。
    private func polygonMask(for card: DetectedCard, in image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        // 使用带 alpha 的 RGB 遮罩：背景纯黑全透明、证件纯白不透明。
        // 这样无论 Quartz 按 alpha 还是按亮度解释遮罩，结果都正确。
        guard let context = CGContext(data: nil,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: card.topLeft.x * CGFloat(width),
                              y: card.topLeft.y * CGFloat(height)))
        path.addLine(to: CGPoint(x: card.topRight.x * CGFloat(width),
                                 y: card.topRight.y * CGFloat(height)))
        path.addLine(to: CGPoint(x: card.bottomRight.x * CGFloat(width),
                                 y: card.bottomRight.y * CGFloat(height)))
        path.addLine(to: CGPoint(x: card.bottomLeft.x * CGFloat(width),
                                 y: card.bottomLeft.y * CGFloat(height)))
        path.closeSubpath()
        context.addPath(path)
        context.fillPath()

        return context.makeImage()
    }

    // MARK: Cropping

    private func crop(toCardBounds image: CGImage, card: DetectedCard) -> CGImage? {
        let xs = [card.topLeft.x, card.topRight.x, card.bottomRight.x, card.bottomLeft.x]
        let ys = [card.topLeft.y, card.topRight.y, card.bottomRight.y, card.bottomLeft.y]
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
            return nil
        }

        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let pad: CGFloat = 2
        // Vision 的 Y 轴朝上，CGImage 裁剪坐标 Y 轴朝下。
        var rect = CGRect(x: minX * width - pad,
                          y: (1 - maxY) * height - pad,
                          width: (maxX - minX) * width + pad * 2,
                          height: (maxY - minY) * height + pad * 2)
        rect = rect.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !rect.isNull, rect.width > 1, rect.height > 1 else { return nil }
        return image.cropping(to: rect)
    }

    // MARK: Perspective correction

    /// 把证件四角拉正，并按身份证标准比例裁切。
    private func rectify(_ image: CGImage, using card: DetectedCard) -> CGImage? {
        let source = CIImage(cgImage: image)
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)

        let filter = CIFilter(name: "CIPerspectiveCorrection")
        filter?.setValue(source, forKey: kCIInputImageKey)
        filter?.setValue(CIVector(x: card.topLeft.x * width, y: card.topLeft.y * height),
                         forKey: "inputTopLeft")
        filter?.setValue(CIVector(x: card.topRight.x * width, y: card.topRight.y * height),
                         forKey: "inputTopRight")
        filter?.setValue(CIVector(x: card.bottomLeft.x * width, y: card.bottomLeft.y * height),
                         forKey: "inputBottomLeft")
        filter?.setValue(CIVector(x: card.bottomRight.x * width, y: card.bottomRight.y * height),
                         forKey: "inputBottomRight")

        guard let corrected = filter?.outputImage else { return nil }

        var extent = corrected.extent
        let targetRatio: CGFloat = cardRatio
        if extent.width / extent.height > targetRatio {
            let newWidth = extent.height * targetRatio
            extent = CGRect(x: extent.minX + (extent.width - newWidth) / 2,
                            y: extent.minY,
                            width: newWidth,
                            height: extent.height)
        } else {
            let newHeight = extent.width / targetRatio
            extent = CGRect(x: extent.minX,
                            y: extent.minY + (extent.height - newHeight) / 2,
                            width: extent.width,
                            height: newHeight)
        }
        extent = extent.intersection(corrected.extent)
        guard !extent.isNull, extent.width > 1, extent.height > 1 else { return nil }
        return ciContext.createCGImage(corrected, from: extent)
    }
}
