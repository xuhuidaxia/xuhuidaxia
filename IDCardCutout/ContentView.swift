import SwiftUI
import PhotosUI

// MARK: - Side model

enum IDSide: String, CaseIterable, Identifiable {
    case front = "front"
    case back = "back"

    var id: String { rawValue }
    var title: String { self == .front ? "正面" : "反面" }
}

/// 每一面独立保存原图、抠图结果与框选状态，互不覆盖。
final class SideData: ObservableObject {
    @Published var sourceImage: UIImage?
    @Published var resultImage: UIImage?
    @Published var photoItem: PhotosPickerItem?
    @Published var corners = CardCorners()
    @Published var manualDone = false
    @Published var lastResultWasManual = false
    @Published var usedFallback = false
}

/// 分享用的可识别包装，配合 .sheet(item:) 保证内容与状态同步。
private struct ShareItem: Identifiable {
    let id = UUID()
    let images: [UIImage]
}

@MainActor
struct ContentView: View {

    @StateObject private var frontData = SideData()
    @StateObject private var backData = SideData()
    /// 当前正在查看/处理的一面
    @State private var side: IDSide = .front
    /// 手动框选所针对的一面（sheet 关闭期间也能记住）
    @State private var manualSide: IDSide = .front

    @State private var showCamera = false
    @State private var isProcessing = false
    @State private var errorMessage: String?
    @State private var straighten = false
    @State private var showSaveAlert = false
    @State private var saveMessage = ""
    @State private var isSaving = false
    @State private var shareItem: ShareItem?
    @State private var showManualCrop = false

    private var data: SideData { data(for: side) }
    private func data(for s: IDSide) -> SideData { s == .front ? frontData : backData }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    privacyBanner
                    sideSwitcher
                    previewCard
                    optionsCard
                    actionButtons
                    if data.manualDone { manualDoneBanner() }
                    if let errorMessage { errorView(errorMessage) }
                    if data.usedFallback { fallbackView() }
                    tipsCard
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("证件抠图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text("v5.0 正反面")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraPicker(selectedImage: Binding(
                    get: { data.sourceImage },
                    set: { newImage in
                        guard let newImage else { return }
                        let target = data
                        target.sourceImage = newImage
                        target.resultImage = nil
                        target.manualDone = false
                        target.usedFallback = false
                        errorMessage = nil
                        Task { await process(side: side) }
                    }
                ))
            }
            .sheet(isPresented: $showManualCrop) {
                if let source = data(for: manualSide).sourceImage {
                    ManualCropView(
                        image: source,
                        corners: Binding(
                            get: { data(for: manualSide).corners },
                            set: { data(for: manualSide).corners = $0 }
                        )
                    ) {
                        Task { await processManual(side: manualSide) }
                    }
                    .presentationDetents([.large])
                }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: item.images)
            }
            .alert("保存结果", isPresented: $showSaveAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(saveMessage)
            }
            .onChange(of: frontData.photoItem) { newItem in
                loadPhoto(newItem, for: .front)
            }
            .onChange(of: backData.photoItem) { newItem in
                loadPhoto(newItem, for: .back)
            }
        }
    }

    // MARK: Sections

    private var privacyBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .font(.title2)
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 3) {
                Text("100% 本地处理")
                    .font(.headline)
                Text("证件照片不会上传网络，全部计算都在你的手机上完成。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    /// 正面 / 反面 切换，并显示各自的处理状态。
    private var sideSwitcher: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("证件面")
                .font(.headline)
            HStack(spacing: 10) {
                ForEach(IDSide.allCases) { s in
                    Button {
                        side = s
                        errorMessage = nil
                    } label: {
                        VStack(spacing: 4) {
                            Text(s.title)
                                .font(.subheadline.weight(.semibold))
                            Text(statusText(for: s))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            s == side ? Color.blue.opacity(0.14) : Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(s == side ? Color.blue : Color.clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("正反面分别选图、抠图；两面都完成后可一次保存或分享。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func statusText(for s: IDSide) -> String {
        let d = data(for: s)
        if d.resultImage != nil { return "已抠图 ✓" }
        if d.sourceImage != nil { return "待抠图" }
        return "未选图"
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(side.title)预览")
                    .font(.headline)
                Spacer()
                if data.resultImage != nil {
                    Text("透明背景")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            ZStack {
                Checkerboard()

                if let result = data.resultImage {
                    Image(uiImage: result)
                        .resizable()
                        .scaledToFit()
                        .padding(24)
                } else if let source = data.sourceImage {
                    Image(uiImage: source)
                        .resizable()
                        .scaledToFit()
                        .padding(24)
                    VStack {
                        Spacer()
                        Text("\(side.title)原图 · 尚未抠图")
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .padding(.bottom, 10)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "creditcard.and.123")
                            .font(.system(size: 52))
                            .foregroundStyle(.tertiary)
                        Text("选择\(side.title)照片开始")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 300)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).stroke(.quaternary, lineWidth: 1)
            }
            .overlay {
                if isProcessing {
                    ZStack {
                        Color.black.opacity(0.25)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        VStack(spacing: 12) {
                            ProgressView()
                                .controlSize(.large)
                            Text("正在识别\(side.title)…")
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                        }
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
        }
    }

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("抠图选项")
                .font(.headline)
            Toggle(isOn: $straighten) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动拉正（透视校正）")
                    Text("按四角把梯形拉成矩形。想自己精确控制倾斜角度，请用下面的「手动框选」，里面有角度滑块。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(isProcessing)
            // 切换开关后，把已有结果的正反面都按原来的方式重算
            .onChange(of: straighten) { _ in
                reprocessAfterOptionChange()
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var actionButtons: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                PhotosPicker(
                    selection: Binding(
                        get: { data.photoItem },
                        set: { data.photoItem = $0 }
                    ),
                    matching: .images
                ) {
                    Label("\(side.title)相册", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    showCamera = true
                } label: {
                    Label("拍\(side.title)", systemImage: "camera")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Button {
                Task { await process(side: side) }
            } label: {
                HStack(spacing: 8) {
                    if isProcessing { ProgressView() }
                    Label(isProcessing ? "正在抠图…" : "抠\(side.title)", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(data.sourceImage == nil || isProcessing)

            Button {
                manualSide = side
                showManualCrop = true
            } label: {
                Label("识别不准？手动框选\(side.title)", systemImage: "crop")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(data.sourceImage == nil || isProcessing)

            if data.resultImage != nil {
                HStack(spacing: 12) {
                    Button {
                        Task { await saveResult(side: side) }
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving { ProgressView() }
                            Label(isSaving ? "正在保存…" : "保存\(side.title)", systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(isSaving)

                    Button {
                        share(side: side)
                    } label: {
                        Label("分享\(side.title)", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }

            // 两面都有结果时，提供一键保存 / 一键分享
            if frontData.resultImage != nil && backData.resultImage != nil {
                HStack(spacing: 12) {
                    Button {
                        Task { await saveBoth() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving { ProgressView() }
                            Label("保存双面", systemImage: "square.stack.3d.down.right")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isSaving)

                    Button {
                        shareBoth()
                    } label: {
                        Label("分享双面", systemImage: "square.and.arrow.up.on.square")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
        }
    }

    private func manualDoneBanner() -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(side.title) · \(data.lastResultWasManual ? "手动框选抠图完成" : "抠图完成")")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("透明背景图片已生成，请点下方保存或分享；另一面可切换后同样处理。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(resultDiagnostic)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }

    /// 结果自检信息：确认抠图确实输出了带透明通道的图，以及尺寸是否合理。
    private var resultDiagnostic: String {
        guard let img = data.resultImage, let cg = img.cgImage else { return "" }
        let info = cg.alphaInfo
        let hasAlpha = (info == .premultipliedLast || info == .premultipliedFirst ||
                        info == .last || info == .first || info == .alphaOnly)
        return String(format: "输出 %d×%d px · 透明通道：%@",
                      Int(img.size.width), Int(img.size.height), hasAlpha ? "有" : "无")
    }

    private func errorView(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.subheadline)
            Spacer(minLength: 0)
        }
        .padding()
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }

    private func fallbackView() -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.blue)
            Text("\(side.title)未自动锁定证件边缘，已按画面中心裁剪。想更精确的话，让证件占满画面、四角清晰后重拍一张。")
                .font(.subheadline)
            Spacer(minLength: 0)
        }
        .padding()
        .background(Color.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
    }

    private var tipsCard: some View {
        DisclosureGroup("拍摄小贴士") {
            VStack(alignment: .leading, spacing: 6) {
                tip("先拍正面：证件完整入镜，四角尽量清晰")
                tip("再切到「反面」拍国徽面，两面各自保存")
                tip("背景与证件颜色差异越大，识别越准")
                tip("避免强反光、阴影或手指遮挡边缘")
            }
            .padding(.top, 8)
        }
        .font(.subheadline)
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func tip(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•")
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    // MARK: Actions

    private func loadPhoto(_ item: PhotosPickerItem?, for s: IDSide) {
        guard let item else { return }
        Task {
            guard let imageData = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: imageData) else { return }
            let target = data(for: s)
            target.sourceImage = image
            target.resultImage = nil
            target.manualDone = false
            target.usedFallback = false
            errorMessage = nil
            await process(side: s)
        }
    }

    private func processManual(side s: IDSide) async {
        guard let source = data(for: s).sourceImage else { return }
        // 先同步保存四角，避免 sheet 关闭后 binding 被复位
        let selected = data(for: s).corners
        let shouldStraighten = straighten
        // 立即关闭选择界面，给出即时反馈；计算放到后台执行
        showManualCrop = false
        isProcessing = true
        errorMessage = nil
        let target = data(for: s)
        target.usedFallback = false
        target.manualDone = false
        target.lastResultWasManual = true

        await Task.detached(priority: .userInitiated) {
            let result = CardCutoutService.shared.cutout(
                source, manualCorners: selected, straighten: shouldStraighten
            )
            await MainActor.run {
                let current = self.data(for: s)
                current.resultImage = result.image
                current.manualDone = true
                self.isProcessing = false
            }
        }.value
    }

    /// 切换「自动拉正」等选项后，正反面各自按上次结果的方式（自动/手动）重新抠图。
    private func reprocessAfterOptionChange() {
        guard !isProcessing else { return }
        Task {
            for s in IDSide.allCases where data(for: s).resultImage != nil {
                if data(for: s).lastResultWasManual {
                    await processManual(side: s)
                } else {
                    await process(side: s)
                }
            }
        }
    }

    private func process(side s: IDSide) async {
        guard let source = data(for: s).sourceImage else { return }
        isProcessing = true
        errorMessage = nil

        let options = CutoutOptions(straighten: straighten)
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try await CardCutoutService.shared.cutout(source, options: options)
            }.value
            let target = data(for: s)
            target.resultImage = result.image
            target.usedFallback = result.usedFallback
            target.lastResultWasManual = false
            target.manualDone = true
        } catch let error as LocalizedError {
            errorMessage = "\(s.title)处理失败：\(error.errorDescription ?? "未知错误")"
        } catch {
            errorMessage = "\(s.title)处理失败：\(error.localizedDescription)"
        }
        isProcessing = false
    }

    private func saveResult(side s: IDSide) async {
        guard let result = data(for: s).resultImage else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await PhotoSaver.save(result)
            saveMessage = "已保存\(s.title)到相册（PNG，背景透明）。"
        } catch let error as LocalizedError {
            saveMessage = error.errorDescription ?? "保存失败"
        } catch {
            saveMessage = "保存失败：\(error.localizedDescription)"
        }
        showSaveAlert = true
    }

    private func saveBoth() async {
        isSaving = true
        defer { isSaving = false }
        var saved: [String] = []
        do {
            for s in IDSide.allCases {
                if let result = data(for: s).resultImage {
                    try await PhotoSaver.save(result)
                    saved.append(s.title)
                }
            }
            saveMessage = saved.isEmpty
                ? "还没有可保存的结果。"
                : "已保存\(saved.joined(separator: "和"))到相册（透明 PNG）。"
        } catch let error as LocalizedError {
            saveMessage = error.errorDescription ?? "保存失败"
        } catch {
            saveMessage = "保存失败：\(error.localizedDescription)"
        }
        showSaveAlert = true
    }

    private func share(side s: IDSide) {
        if let image = data(for: s).resultImage {
            shareItem = ShareItem(images: [image])
        }
    }

    private func shareBoth() {
        var images: [UIImage] = []
        for s in IDSide.allCases {
            if let image = data(for: s).resultImage { images.append(image) }
        }
        if !images.isEmpty { shareItem = ShareItem(images: images) }
    }
}
