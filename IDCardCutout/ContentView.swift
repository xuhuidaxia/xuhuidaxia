import SwiftUI
import PhotosUI

/// 分享用的可识别包装，配合 .sheet(item:) 保证内容与状态同步。
private struct ShareItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

@MainActor
struct ContentView: View {

    @State private var sourceImage: UIImage?
    @State private var resultImage: UIImage?
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var isProcessing = false
    @State private var errorMessage: String?
    @State private var fallbackWarning = false
    @State private var straighten = false
    @State private var showSaveAlert = false
    @State private var saveMessage = ""
    @State private var isSaving = false
    @State private var shareItem: ShareItem?
    @State private var showManualCrop = false
    @State private var manualCorners = CardCorners()
    @State private var manualDone = false
    /// 记录上次结果来自手动框选还是自动识别，切换选项时按同样方式重算
    @State private var lastResultWasManual = false
    /// 自检报告
    @State private var diagnoseText = ""
    @State private var showDiagnose = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    privacyBanner
                    previewCard
                    optionsCard
                    actionButtons
                    diagnoseCard
                    if manualDone { manualDoneBanner() }
                    if let errorMessage { errorView(errorMessage) }
                    if fallbackWarning { fallbackView() }
                    tipsCard
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("证件抠图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text("v4.0")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraPicker(selectedImage: $sourceImage)
            }
            .sheet(isPresented: $showManualCrop) {
                if let source = sourceImage {
                    ManualCropView(image: source, corners: $manualCorners) {
                        processManual()
                    }
                    .presentationDetents([.large])
                }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.image])
            }
            .alert("保存结果", isPresented: $showSaveAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(saveMessage)
            }
            .onChange(of: photoItem) { newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        sourceImage = image
                    }
                }
            }
            .onChange(of: sourceImage) { newImage in
                if newImage != nil {
                    resultImage = nil
                    errorMessage = nil
                    fallbackWarning = false
                    manualDone = false
                    // 选好照片后自动开始抠图，无需再点按钮。
                    Task { await process() }
                }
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

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("预览")
                    .font(.headline)
                Spacer()
                if resultImage != nil {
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

                if let result = resultImage {
                    Image(uiImage: result)
                        .resizable()
                        .scaledToFit()
                        .padding(24)
                } else if let source = sourceImage {
                    Image(uiImage: source)
                        .resizable()
                        .scaledToFit()
                        .padding(24)
                    VStack {
                        Spacer()
                        Text("原图 · 尚未抠图")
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
                        Text("选择一张证件照片开始")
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
                            Text("正在识别证件…")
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
            // 切换开关后立即按当前结果的方式重新抠图，让设置马上生效
            .onChange(of: straighten) { _ in
                reprocessAfterOptionChange()
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    /// 自检卡片：把抠图每个环节的真实数据显示出来，便于定位问题。
    private var diagnoseCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                runDiagnose()
            } label: {
                Label("一键自检（排查为什么抠图不工作）", systemImage: "ladybug.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(sourceImage == nil)

            if showDiagnose {
                Text(diagnoseText)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func runDiagnose() {
        guard let source = sourceImage else { return }
        let text = CardCutoutService.shared.diagnose(source)
        diagnoseText = text
        showDiagnose = true
    }

    private var actionButtons: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label("相册", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    showCamera = true
                } label: {
                    Label("拍照", systemImage: "camera")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Button {
                Task { await process() }
            } label: {
                HStack(spacing: 8) {
                    if isProcessing {
                        ProgressView()
                    }
                    Label(isProcessing ? "正在抠图…" : "开始抠图", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(sourceImage == nil || isProcessing)

            Button {
                showManualCrop = true
            } label: {
                Label("识别不准？手动框选证件", systemImage: "crop")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(sourceImage == nil || isProcessing)

            if resultImage != nil {
                HStack(spacing: 12) {
                    Button {
                        Task { await saveResult() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving { ProgressView() }
                            Label(isSaving ? "正在保存…" : "保存到相册", systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(isSaving)

                    Button {
                        if let result = resultImage {
                            shareItem = ShareItem(image: result)
                        }
                    } label: {
                        Label("分享", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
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
                Text(lastResultWasManual ? "手动框选抠图完成" : "抠图完成")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("透明背景图片已生成，请点下方「保存到相册」保存，或点「分享」发送。")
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
        guard let img = resultImage, let cg = img.cgImage else { return "" }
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
            Text("未自动锁定证件边缘，已按画面中心裁剪。想更精确的话，让证件占满画面、四角清晰后重拍一张。")
                .font(.subheadline)
            Spacer(minLength: 0)
        }
        .padding()
        .background(Color.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
    }

    private var tipsCard: some View {
        DisclosureGroup("拍摄小贴士") {
            VStack(alignment: .leading, spacing: 6) {
                tip("证件完整入镜，四角尽量清晰")
                tip("背景与证件颜色差异越大，识别越准")
                tip("避免强反光、阴影或手指遮挡边缘")
                tip("光线均匀时抠图边缘更干净")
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

    private func processManual() {
        guard let source = sourceImage else { return }
        // 先同步保存四角，避免 sheet 关闭后 binding 被复位
        let selected = manualCorners
        let shouldStraighten = straighten
        // 立即关闭选择界面，给出即时反馈；计算放到后台执行
        showManualCrop = false
        isProcessing = true
        errorMessage = nil
        fallbackWarning = false
        manualDone = false
        lastResultWasManual = true
        Task.detached(priority: .userInitiated) {
            let result = CardCutoutService.shared.cutout(
                source, manualCorners: selected, straighten: shouldStraighten
            )
            await MainActor.run {
                resultImage = result.image
                isProcessing = false
                manualDone = true
            }
        }
    }

    /// 切换「自动拉正」等选项后，按上次结果的方式（自动/手动）重新抠图。
    private func reprocessAfterOptionChange() {
        guard sourceImage != nil, resultImage != nil, !isProcessing else { return }
        if lastResultWasManual {
            processManual()
        } else {
            Task { await process() }
        }
    }

    private func process() async {
        guard let source = sourceImage else { return }
        isProcessing = true
        errorMessage = nil

        let options = CutoutOptions(straighten: straighten)
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try await CardCutoutService.shared.cutout(source, options: options)
            }.value
            resultImage = result.image
            fallbackWarning = result.usedFallback
            lastResultWasManual = false
        } catch let error as LocalizedError {
            errorMessage = error.errorDescription ?? "处理失败"
        } catch {
            errorMessage = error.localizedDescription
        }
        isProcessing = false
    }

    private func saveResult() async {
        guard let result = resultImage else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await PhotoSaver.save(result)
            saveMessage = "已保存到相册（PNG，背景透明）。"
        } catch let error as LocalizedError {
            saveMessage = error.errorDescription ?? "保存失败"
        } catch {
            saveMessage = "保存失败：\(error.localizedDescription)"
        }
        showSaveAlert = true
    }
}
