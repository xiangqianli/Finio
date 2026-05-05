import SwiftUI
import PhotosUI
import SwiftData
import Vision
import os.log

private let importLog = Logger(subsystem: "com.finio", category: "SmartImport")

// MARK: - Main Smart Import View

struct FOSmartImportView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss)      private var dismiss

    struct FOManualAssemblyInput {
        let image: UIImage
        let lines: [FOOCRTextLine]
        let isFallback: Bool
        let firstParsed: FOParsedTransaction?
    }

    enum Phase {
        case idle
        case editing(UIImage)          // region select + mosaic
        case scanning
        case reviewing([FOParsedTransaction], FOManualAssemblyInput)  // auto-parse preview
        case assembling(FOManualAssemblyInput)
        case done(Int)
    }

    @State private var phase: Phase = .idle
    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var errorMessage: String? = nil

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .idle:
                    FOImportIdleView(
                        onImagePicked: { image in
                            Task { await runOCR(on: image) }
                        },
                        onEditImagePicked: { image in
                            withAnimation { phase = .editing(image) }
                        }
                    )
                case .editing(let image):
                    FOImageEditorView(image: image) { croppedImage in
                        Task { await runOCR(on: croppedImage) }
                    } onCancel: {
                        phase = .idle
                    }
                    .navigationBarBackButtonHidden()
                case .scanning:
                    scanningView
                case .reviewing(let candidates, let input):
                    FOTransactionReviewView(
                        candidates: candidates,
                        lines: input.lines,
                        onConfirmAll: { records in
                            records.forEach { modelContext.insert($0) }
                            phase = .done(records.count)
                        },
                        onManual: { phase = .assembling(input) },
                        onCancel: { phase = .idle }
                    )
                case .assembling(let input):
                    FOBlockAssemblyView(image: input.image, lines: input.lines, isFallback: input.isFallback, parsed: input.firstParsed) { record in
                        modelContext.insert(record)
                        phase = .done(1)
                    } onCancel: {
                        phase = .idle
                    }
                case .done(let count):
                    doneView(count: count)
                }
            }
            .navigationTitle("智能导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(Color.foTextSecondary)
                }
            }
            .alert("识别失败", isPresented: .constant(errorMessage != nil)) {
                Button("好的") { errorMessage = nil; phase = .idle }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    // MARK: Scanning spinner

    private var scanningView: some View {
        VStack(spacing: 24) {
            Spacer()
            ProgressView().scaleEffect(1.5).tint(Color.foPrimary)
            Text("正在识别文字内容…")
                .font(.headline).foregroundStyle(Color.foTextSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.foBackground)
    }

    // MARK: Done

    private func doneView(count: Int) -> some View {
        VStack(spacing: 24) {
            Spacer()
            ZStack {
                Circle().fill(Color.foAccent.opacity(0.12)).frame(width: 100, height: 100)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 56)).foregroundStyle(Color.foAccent)
            }
            Text("导入成功").font(.title2.bold()).foregroundStyle(Color.foTextPrimary)
            Text("已导入 \(count) 条交易记录").font(.subheadline).foregroundStyle(Color.foTextSecondary)
            Button("完成") { dismiss() }
                .font(.subheadline.bold()).foregroundStyle(.white)
                .frame(width: 160).padding(.vertical, 14)
                .background(FOGradient.accent)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Spacer()
        }
        .frame(maxWidth: .infinity).background(Color.foBackground)
    }

    // MARK: OCR

    private func runOCR(on image: UIImage) async {
        importLog.info("[Import] UIImage size=\(image.size.width)x\(image.size.height) scale=\(image.scale) orientation=\(image.imageOrientation.rawValue)")
        await MainActor.run { phase = .scanning }
        guard let cgImage = image.cgImage else {
            importLog.error("[Import] cgImage is nil — cannot proceed")
            await MainActor.run { errorMessage = "图片无法处理，请重试" }
            return
        }
        importLog.info("[Import] cgImage size=\(cgImage.width)x\(cgImage.height)px bitsPerPixel=\(cgImage.bitsPerPixel)")
        do {
            let ocrLines = try await FOOCRService.shared.recognize(cgImage: cgImage)
            importLog.info("[Import] OCR returned \(ocrLines.count) lines")
            for (i, l) in ocrLines.enumerated() {
                importLog.debug("[Import] line[\(i)] '\(l.trimmedText)' bbox=\(l.boundingBox.debugDescription)")
            }
            let normalizedLines = ocrLines.filter { !$0.trimmedText.isEmpty }
            let parsed = FOTransactionParser.parse(lines: normalizedLines)
            importLog.info("[Import] parser produced \(parsed.count) transactions from \(normalizedLines.count) lines")
            let manualInput = FOManualAssemblyInput(image: image, lines: normalizedLines, isFallback: parsed.isEmpty, firstParsed: parsed.first)
            await MainActor.run {
                if normalizedLines.isEmpty {
                    errorMessage = "未识别到文字，请尝试更清晰的截图"
                } else if parsed.isEmpty {
                    phase = .assembling(manualInput)
                } else {
                    phase = .reviewing(parsed, manualInput)
                }
            }
        } catch {
            importLog.error("[Import] OCR error: \(error.localizedDescription)")
            await MainActor.run { errorMessage = error.localizedDescription }
        }
    }
}

// MARK: - Idle (image picker)

private struct FOImportIdleView: View {
    let onImagePicked: (UIImage) -> Void         // direct OCR
    let onEditImagePicked: (UIImage) -> Void     // crop + mosaic first
    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var editSelectedItem: PhotosPickerItem? = nil

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                FOGradient.hero
                VStack(spacing: 12) {
                    Image(systemName: "doc.viewfinder.fill")
                        .font(.system(size: 52)).foregroundStyle(.white)
                    Text("从截图识别交易")
                        .font(.title2.bold()).foregroundStyle(.white)
                    Text("选择账单截图，自动提取金额、商户、日期")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 40)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .padding(16)

            VStack(alignment: .leading, spacing: 12) {
                Text("两步完成录入").font(.headline).foregroundStyle(Color.foTextPrimary)
                FOImportTipRow(icon: "text.viewfinder",   title: "自动识别",   desc: "OCR 提取金额、日期、商户等信息")
                FOImportTipRow(icon: "hand.tap.fill",     title: "确认导入",   desc: "检查识别结果，一键写入账本")
            }
            .padding(16)
            .background(Color.foCard)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
            .padding(.horizontal, 16)

            Spacer()

            VStack(spacing: 10) {
                // Primary: direct OCR
                PhotosPicker(selection: $selectedItem, matching: .images) {
                    HStack(spacing: 10) {
                        Image(systemName: "photo.fill")
                        Text("选择截图").font(.subheadline.bold())
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(FOGradient.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .onChange(of: selectedItem) { _, item in
                    guard let item else { return }
                    Task {
                        guard let data = try? await item.loadTransferable(type: Data.self),
                              let image = UIImage(data: data) else { return }
                        await MainActor.run { onImagePicked(image) }
                    }
                }

                // Secondary: edit first (hidden tool)
                PhotosPicker(selection: $editSelectedItem, matching: .images) {
                    HStack(spacing: 6) {
                        Image(systemName: "crop").font(.caption)
                        Text("截图 / 马赛克后识别").font(.caption)
                    }
                    .foregroundStyle(Color.foTextSecondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Color.foCard)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .onChange(of: editSelectedItem) { _, item in
                    guard let item else { return }
                    Task {
                        guard let data = try? await item.loadTransferable(type: Data.self),
                              let image = UIImage(data: data) else { return }
                        await MainActor.run { onEditImagePicked(image) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(Color.foBackground)
    }
}

private struct FOImportTipRow: View {
    let icon: String; let title: String; let desc: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(FOGradient.primary).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Color.foTextPrimary)
                Text(desc).font(.caption).foregroundStyle(Color.foTextSecondary)
            }
        }
    }
}

// MARK: - Image Editor (crop region + mosaic)

struct FOImageEditorView: View {
    let image: UIImage
    let onConfirm: (UIImage) -> Void
    let onCancel: () -> Void

    /// Stored in IMAGE unit coordinates (0–1 of actual pixel dimensions)
    @State private var cropRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    @State private var mosaicRects: [CGRect] = []
    @State private var mode: EditorMode = .crop
    @State private var dragStart: CGPoint? = nil
    @State private var currentMosaicImg: CGRect? = nil

    enum EditorMode { case crop, mosaic }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                Text("框选区域").tag(EditorMode.crop)
                Text("马赛克").tag(EditorMode.mosaic)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Color.foBackground)

            GeometryReader { geo in
                let size = geo.size
                // Actual rect where the image is drawn (scaledToFit letterboxing)
                let imgScale = min(size.width / image.size.width, size.height / image.size.height)
                let dW = image.size.width * imgScale
                let dH = image.size.height * imgScale
                let imgRect = CGRect(x: (size.width - dW) / 2, y: (size.height - dH) / 2,
                                     width: dW, height: dH)

                ZStack {
                    Image(uiImage: image)
                        .resizable().scaledToFit()
                        .frame(width: size.width, height: size.height)

                    CropDimOverlay(canvasRect: toCanvas(cropRect, img: imgRect), canvasSize: size)

                    ForEach(Array(mosaicRects.enumerated()), id: \.offset) { _, rect in
                        MosaicTile(canvasRect: toCanvas(rect, img: imgRect))
                    }
                    if let cur = currentMosaicImg {
                        let cr = toCanvas(cur, img: imgRect)
                        Rectangle()
                            .fill(Color.black.opacity(0.35))
                            .frame(width: cr.width, height: cr.height)
                            .position(x: cr.midX, y: cr.midY)
                    }

                    if mode == .crop {
                        CropHandleOverlayCanvas(
                            canvasRect: toCanvas(cropRect, img: imgRect)
                        ) { newCanvas in
                            cropRect = toImage(newCanvas, img: imgRect)
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { val in
                            guard mode == .mosaic else { return }
                            let start = dragStart ?? val.startLocation
                            dragStart = start
                            let minX = min(start.x, val.location.x)
                            let minY = min(start.y, val.location.y)
                            let w = abs(val.location.x - start.x)
                            let h = abs(val.location.y - start.y)
                            currentMosaicImg = toImage(
                                CGRect(x: minX, y: minY, width: max(w, 4), height: max(h, 4)),
                                img: imgRect
                            )
                        }
                        .onEnded { _ in
                            guard mode == .mosaic else { return }
                            if let r = currentMosaicImg { mosaicRects.append(r) }
                            currentMosaicImg = nil; dragStart = nil
                        }
                )
            }
            .background(Color.black)

            Text(mode == .crop ? "拖动边框调整识别区域" : "在需要遮盖的区域画矩形")
                .font(.caption).foregroundStyle(Color.foTextSecondary)
                .padding(.vertical, 8)

            HStack(spacing: 12) {
                Button { onCancel() } label: {
                    Text("取消")
                        .font(.subheadline).foregroundStyle(Color.foTextSecondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color.foCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if !mosaicRects.isEmpty {
                    Button {
                        withAnimation { _ = mosaicRects.removeLast() }
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.subheadline)
                            .foregroundStyle(Color.foTextSecondary)
                            .frame(width: 50).padding(.vertical, 14)
                            .background(Color.foCard)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                Button { confirmAndProcess() } label: {
                    Text("识别")
                        .font(.subheadline.bold()).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(FOGradient.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24).padding(.top, 4)
            .background(Color.foBackground)
        }
        .background(Color.foBackground)
        .navigationBarBackButtonHidden()
    }

    // MARK: - Coordinate helpers (image unit ↔ canvas pixel)

    private func toCanvas(_ r: CGRect, img: CGRect) -> CGRect {
        CGRect(x: img.minX + r.minX * img.width,
               y: img.minY + r.minY * img.height,
               width: r.width * img.width,
               height: r.height * img.height)
    }

    private func toImage(_ r: CGRect, img: CGRect) -> CGRect {
        let x = max(0, min(1, (r.minX - img.minX) / img.width))
        let y = max(0, min(1, (r.minY - img.minY) / img.height))
        let w = max(0.05, min(1 - x, r.width / img.width))
        let h = max(0.05, min(1 - y, r.height / img.height))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func confirmAndProcess() {
        let imgW = image.size.width
        let imgH = image.size.height

        let mosaicRenderer = UIGraphicsImageRenderer(size: image.size)
        let mosaiced = mosaicRenderer.image { ctx in
            image.draw(at: .zero)
            for rect in mosaicRects {
                let px = CGRect(x: rect.minX * imgW, y: rect.minY * imgH,
                                width: rect.width * imgW, height: rect.height * imgH)
                ctx.cgContext.setFillColor(UIColor.black.cgColor)
                ctx.cgContext.fill(px)
            }
        }

        let cropPx = CGRect(x: cropRect.minX * imgW, y: cropRect.minY * imgH,
                            width: cropRect.width * imgW, height: cropRect.height * imgH)
        let cropRenderer = UIGraphicsImageRenderer(size: cropPx.size)
        let cropped = cropRenderer.image { _ in
            mosaiced.draw(at: CGPoint(x: -cropPx.minX, y: -cropPx.minY))
        }
        onConfirm(cropped)
    }
}

// Canvas-coordinate dim overlay
private struct CropDimOverlay: View {
    let canvasRect: CGRect
    let canvasSize: CGSize
    var body: some View {
        Canvas { ctx, sz in
            var full = Path(CGRect(origin: .zero, size: sz))
            let cut = Path(canvasRect)
            full.addPath(cut)
            ctx.fill(full, with: .color(.black.opacity(0.45)), style: FillStyle(eoFill: true))
            ctx.stroke(cut, with: .color(Color.foPrimary), lineWidth: 2)
        }
        .allowsHitTesting(false)
    }
}

// Draggable crop handles in canvas-pixel coordinates
private struct CropHandleOverlayCanvas: View {
    let canvasRect: CGRect
    let onDrag: (CGRect) -> Void

    var body: some View {
        ZStack {
            ForEach(Corner.allCases, id: \.self) { corner in
                Circle().fill(Color.white).frame(width: 20, height: 20)
                    .shadow(radius: 2)
                    .position(cornerPos(corner))
                    .gesture(DragGesture().onChanged { val in drag(corner, to: val.location) })
            }
        }
        .allowsHitTesting(true)
    }

    enum Corner: CaseIterable { case tl, tr, bl, br }

    private func cornerPos(_ c: Corner) -> CGPoint {
        switch c {
        case .tl: return CGPoint(x: canvasRect.minX, y: canvasRect.minY)
        case .tr: return CGPoint(x: canvasRect.maxX, y: canvasRect.minY)
        case .bl: return CGPoint(x: canvasRect.minX, y: canvasRect.maxY)
        case .br: return CGPoint(x: canvasRect.maxX, y: canvasRect.maxY)
        }
    }

    private func drag(_ c: Corner, to pt: CGPoint) {
        let s: CGFloat = 20 // min size px
        let r: CGRect
        switch c {
        case .tl: r = CGRect(x: min(pt.x, canvasRect.maxX - s), y: min(pt.y, canvasRect.maxY - s),
                             width: canvasRect.maxX - min(pt.x, canvasRect.maxX - s),
                             height: canvasRect.maxY - min(pt.y, canvasRect.maxY - s))
        case .tr: r = CGRect(x: canvasRect.minX, y: min(pt.y, canvasRect.maxY - s),
                             width: max(pt.x - canvasRect.minX, s),
                             height: canvasRect.maxY - min(pt.y, canvasRect.maxY - s))
        case .bl: r = CGRect(x: min(pt.x, canvasRect.maxX - s), y: canvasRect.minY,
                             width: canvasRect.maxX - min(pt.x, canvasRect.maxX - s),
                             height: max(pt.y - canvasRect.minY, s))
        case .br: r = CGRect(x: canvasRect.minX, y: canvasRect.minY,
                             width: max(pt.x - canvasRect.minX, s),
                             height: max(pt.y - canvasRect.minY, s))
        }
        onDrag(r)
    }
}

// Black mosaic tile at canvas-pixel position
private struct MosaicTile: View {
    let canvasRect: CGRect
    var body: some View {
        Rectangle()
            .fill(Color.black.opacity(0.55))
            .frame(width: canvasRect.width, height: canvasRect.height)
            .position(x: canvasRect.midX, y: canvasRect.midY)
            .allowsHitTesting(false)
    }
}

// MARK: - Block Assembly View

struct FOBlockAssemblyView: View {
    let image: UIImage
    let lines: [FOOCRTextLine]
    let isFallback: Bool
    let parsed: FOParsedTransaction?
    let onSave: (FOTransactionRecord) -> Void
    let onCancel: () -> Void

    @State private var amountToken: String  = ""
    @State private var noteToken:   String  = ""
    @State private var catToken:    String  = ""
    @State private var dateToken:   Date    = Date()
    @State private var isIncome:    Bool    = false
    @State private var assignedFields: [Int: AssignField] = [:]
    @State private var activeField: AssignField? = nil
    @State private var showDatePicker = false
    @State private var detectedDate: Date? = nil

    enum AssignField: String, CaseIterable {
        case amount = "金额", note = "备注", category = "分类"
        var color: Color {
            switch self { case .amount: return .foPrimary; case .note: return .foAccentDark; case .category: return .foGradientEnd }
        }
        var icon: String {
            switch self { case .amount: return "yensign.circle.fill"; case .note: return "text.bubble.fill"; case .category: return "tag.fill" }
        }
    }

    private var orderedLines: [FOOCRTextLine] {
        lines.sorted {
            if abs($0.midY - $1.midY) > 0.012 {
                return $0.midY > $1.midY
            }
            return $0.minX < $1.minX
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // ── Field selector ──
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AssignField.allCases, id: \.self) { field in
                        Button {
                            withAnimation(.spring(response: 0.25)) {
                                activeField = activeField == field ? nil : field
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: field.icon).font(.caption2)
                                Text(field.rawValue).font(.caption.bold())
                                if !fieldValue(field).isEmpty {
                                    Text(fieldValue(field))
                                        .font(.caption2)
                                        .lineLimit(1).truncationMode(.middle)
                                        .frame(maxWidth: 80)
                                }
                            }
                            .foregroundStyle(activeField == field ? .white : field.color)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(activeField == field ? field.color : field.color.opacity(0.12))
                            .clipShape(Capsule())
                        }
                    }

                    // Income/Expense toggle
                    Button {
                        withAnimation { isIncome.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isIncome ? "arrow.down.left" : "arrow.up.right")
                                .font(.caption2)
                            Text(isIncome ? "收入" : "支出").font(.caption.bold())
                        }
                        .foregroundStyle(isIncome ? Color.foAccentDark : Color.foPrimary)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background((isIncome ? Color.foAccentDark : Color.foPrimary).opacity(0.12))
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .background(Color.foBackground)

            FOAssemblyPreviewCard(
                image: image,
                lines: orderedLines,
                activeField: activeField,
                assignedFields: assignedFields,
                onSelect: assign
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            // ── Hint ──
            if let field = activeField {
                Text("点击下方文字块，将内容设为「\(field.rawValue)」")
                    .font(.caption).foregroundStyle(field.color)
                    .padding(.bottom, 6)
            } else if isFallback {
                Text("未命中特征分块，已回退到普通 OCR。可直接点原图上的文字块进行选择。")
                    .font(.caption)
                    .foregroundStyle(Color.foTextSecondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            } else {
                Text("先选择上方字段，再点击文字块填充")
                    .font(.caption).foregroundStyle(Color.foTextSecondary)
                    .padding(.bottom, 6)
            }

            // ── Token grid ──
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 8)], spacing: 8) {
                    ForEach(Array(orderedLines.enumerated()), id: \.offset) { idx, line in
                        TokenChip(
                            text: line.trimmedText,
                            isAssigned: assignedFields[idx] != nil,
                            assignedField: fieldForIndex(idx),
                            activeField: activeField
                        )
                        .onTapGesture { assign(idx) }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 120)
            }
        }
        .background(Color.foBackground)
        .overlay(alignment: .bottom) { bottomPanel }
        .onAppear { detectDateFromTokens(); prefillFromParsed() }
    }

    // MARK: Bottom panel

    private var bottomPanel: some View {
        VStack(spacing: 0) {
            Divider()
            // Date row
            HStack(spacing: 0) {
                Image(systemName: "calendar").font(.subheadline)
                    .foregroundStyle(Color.foTextSecondary).padding(.leading, 16)
                Button {
                    withAnimation { showDatePicker.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(dateToken.formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline.bold())
                            .foregroundStyle(detectedDate != nil ? Color.foPrimary : Color.foTextPrimary)
                        Image(systemName: "chevron.down.circle")
                            .font(.caption).foregroundStyle(Color.foTextSecondary)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
                if detectedDate != nil {
                    Text("已从截图识别").font(.caption2).foregroundStyle(Color.foPrimary.opacity(0.8))
                }
                Spacer()
            }
            .frame(height: 40)

            if showDatePicker {
                DatePicker("", selection: $dateToken, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Color.foPrimary)
                    .padding(.horizontal, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Save / cancel
            HStack(spacing: 12) {
                Button { onCancel() } label: {
                    Text("重新选图")
                        .font(.subheadline).foregroundStyle(Color.foTextSecondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color.foCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                Button { saveRecord() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark")
                        Text("保存记录")
                    }
                    .font(.subheadline.bold()).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(canSave ? AnyShapeStyle(FOGradient.primary) : AnyShapeStyle(Color.foTextSecondary.opacity(0.4)))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .disabled(!canSave)
            }
            .padding(.horizontal, 16).padding(.bottom, 24).padding(.top, 8)
        }
        .background(Color.foBackground.opacity(0.97))
    }

    // MARK: Helpers

    private func fieldValue(_ field: AssignField) -> String {
        switch field {
        case .amount:   return amountToken
        case .note:     return noteToken
        case .category: return catToken
        }
    }

    private func fieldForIndex(_ idx: Int) -> AssignField? {
        assignedFields[idx]
    }

    private func assign(_ idx: Int) {
        guard let field = activeField else { return }
        let token = orderedLines[idx].trimmedText

        // Remove prior index assigned to this field.
        assignedFields = assignedFields.filter { $0.value != field }

        withAnimation(.spring(response: 0.2)) {
            switch field {
            case .amount:
                // Strip leading minus sign and currency symbols so amount is always positive
                amountToken = token
                    .replacingOccurrences(of: "-", with: "")
                    .replacingOccurrences(of: "¥", with: "")
                    .replacingOccurrences(of: "\u{FFE5}", with: "")
                    .replacingOccurrences(of: "$", with: "")
                    .trimmingCharacters(in: .whitespaces)
            case .note:     noteToken   = token
            case .category: catToken    = token
            }
            assignedFields[idx] = field
        }

        if let d = FOTransactionParser.extractDate(from: token) {
            detectedDate = d; dateToken = d
        }
    }

    private func prefillFromParsed() {
        guard let p = parsed else { return }
        if amountToken.isEmpty { amountToken = p.amount.foFormatted() }
        if noteToken.isEmpty   { noteToken   = p.note }
        isIncome     = p.isIncome
        dateToken    = p.date
        detectedDate = p.date
    }

    private func detectDateFromTokens() {
        for token in orderedLines.map(\.trimmedText) {
            if let d = FOTransactionParser.extractDate(from: token) {
                detectedDate = d; dateToken = d; return
            }
        }
    }

    private var canSave: Bool { !amountToken.isEmpty }

    private func saveRecord() {
        let amount = FOTransactionParser.extractAmount(from: amountToken) ?? Decimal(string: amountToken.filter { $0.isNumber || $0 == "." }) ?? 0
        guard amount > 0 else { return }
        let category = FOTransactionParser.detectCategory(text: catToken.isEmpty ? noteToken : catToken)
        let record = FOTransactionRecord(
            amount: amount,
            currency: "CNY",
            category: category,
            note: noteToken.isEmpty ? nil : noteToken,
            date: dateToken,
            isIncome: isIncome
        )
        onSave(record)
    }
}

private struct FOAssemblyPreviewCard: View {
    let image: UIImage
    let lines: [FOOCRTextLine]
    let activeField: FOBlockAssemblyView.AssignField?
    let assignedFields: [Int: FOBlockAssemblyView.AssignField]
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("原图定位")
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.foTextPrimary)
                Spacer()
                Text("点图上文字块可直接选")
                    .font(.caption2)
                    .foregroundStyle(Color.foTextSecondary)
            }

            GeometryReader { proxy in
                let container = proxy.size
                let fittedFrame = fittedImageFrame(imageSize: image.size, containerSize: container)

                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.black.opacity(0.04))

                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: container.width, height: container.height)
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        let rect = overlayRect(for: line.boundingBox, in: fittedFrame)
                        let fillColor = overlayFillColor(for: index)
                        let strokeColor = overlayStrokeColor(for: index)
                        let lineWidth = overlayLineWidth(for: index)

                        Button {
                            onSelect(index)
                        } label: {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(fillColor)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(strokeColor, lineWidth: lineWidth)
                                )
                        }
                        .buttonStyle(.plain)
                        .frame(width: max(rect.width, 36), height: max(rect.height, 24))
                        .position(x: rect.midX, y: rect.midY)
                        .disabled(activeField == nil)
                    }
                }
            }
            .frame(height: 220)
        }
        .padding(12)
        .background(Color.foCard)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }

    private func overlayFillColor(for index: Int) -> Color {
        let baseColor = assignedFields[index]?.color ?? activeField?.color ?? .foAccent
        return baseColor.opacity(assignedFields[index] != nil ? 0.22 : 0.08)
    }

    private func overlayStrokeColor(for index: Int) -> Color {
        assignedFields[index]?.color ?? activeField?.color ?? Color.white.opacity(0.8)
    }

    private func overlayLineWidth(for index: Int) -> CGFloat {
        assignedFields[index] != nil ? 2 : 1
    }

    private func fittedImageFrame(imageSize: CGSize, containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }

        let imageAspect = imageSize.width / imageSize.height
        let containerAspect = containerSize.width / containerSize.height

        if imageAspect > containerAspect {
            let width = containerSize.width
            let height = width / imageAspect
            return CGRect(x: 0, y: (containerSize.height - height) / 2, width: width, height: height)
        }

        let height = containerSize.height
        let width = height * imageAspect
        return CGRect(x: (containerSize.width - width) / 2, y: 0, width: width, height: height)
    }

    private func overlayRect(for box: CGRect, in frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX + box.minX * frame.width,
            y: frame.minY + (1 - box.maxY) * frame.height,
            width: box.width * frame.width,
            height: box.height * frame.height
        )
    }
}

// MARK: Token Chip

private struct TokenChip: View {
    let text: String
    let isAssigned: Bool
    let assignedField: FOBlockAssemblyView.AssignField?
    let activeField: FOBlockAssemblyView.AssignField?

    var body: some View {
        Text(text)
            .font(.caption.bold())
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(minWidth: 60)
            .foregroundStyle(isAssigned ? .white : (activeField != nil ? Color.foTextPrimary : Color.foTextSecondary))
            .background(
                isAssigned
                    ? AnyShapeStyle(assignedField?.color ?? Color.foTextSecondary)
                    : (activeField != nil
                        ? AnyShapeStyle(Color.foCard.shadow(.drop(color: .black.opacity(0.08), radius: 2)))
                        : AnyShapeStyle(Color.foCard))
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(
                        isAssigned ? Color.clear : (activeField?.color ?? Color.foBorder).opacity(0.5),
                        lineWidth: 1
                    )
            )
            .scaleEffect(isAssigned ? 1.03 : 1.0)
            .animation(.spring(response: 0.2), value: isAssigned)
    }
}

#Preview {
    FOSmartImportView()
        .modelContainer(for: [FOTransactionRecord.self], inMemory: true)
}

// MARK: - Transaction Review View

private struct FOTransactionReviewView: View {
    let candidates: [FOParsedTransaction]
    let lines: [FOOCRTextLine]
    let onConfirmAll: ([FOTransactionRecord]) -> Void
    let onManual: () -> Void
    let onCancel: () -> Void

    @State private var edited: [FOParsedTransaction] = []

    private var tokens: [String] {
        lines.map(\.trimmedText).filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("识别结果").font(.headline).foregroundStyle(Color.foTextPrimary)
                    Text("共 \(edited.count) 条交易 · 点击字段可修改")
                        .font(.caption).foregroundStyle(Color.foTextSecondary)
                }
                Spacer()
                Button("重新选图") { onCancel() }
                    .font(.caption).foregroundStyle(Color.foTextSecondary)
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)

            Divider()

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(edited.indices, id: \.self) { i in
                        FOReviewCard(tx: $edited[i], tokens: tokens)
                    }
                }
                .padding(16)
                .padding(.bottom, 96)
            }
        }
        .background(Color.foBackground)
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 12) {
                    Button { onManual() } label: {
                        Text("手动选择")
                            .font(.subheadline).foregroundStyle(Color.foTextSecondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color.foCard)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    Button {
                        let records = edited.map { tx in
                            FOTransactionRecord(
                                amount: tx.amount,
                                currency: tx.currency,
                                category: tx.category,
                                note: tx.note.isEmpty ? nil : tx.note,
                                date: tx.date,
                                isIncome: tx.isIncome
                            )
                        }
                        onConfirmAll(records)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                            Text("导入全部（\(edited.count) 条）")
                        }
                        .font(.subheadline.bold()).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(AnyShapeStyle(FOGradient.primary))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24).padding(.top, 8)
            }
            .background(Color.foBackground.opacity(0.97))
        }
        .onAppear { edited = candidates }
    }
}

// MARK: - Review Card (editable)

private struct FOReviewCard: View {
    @Binding var tx: FOParsedTransaction
    let tokens: [String]

    @State private var editingField: FieldKind? = nil

    enum FieldKind: String, Identifiable {
        case note = "备注", amount = "金额"
        var id: String { rawValue }
    }

    var body: some View {
        HStack(spacing: 12) {
            // Category icon — tap to switch category
            Menu {
                ForEach(FOTransactionCategory.allCases) { cat in
                    Button(categoryName(cat)) { tx.category = cat }
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(tx.isIncome ? Color.foAccentDark.opacity(0.12) : Color.foAccent.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: categoryIcon)
                        .font(.system(size: 16))
                        .foregroundStyle(tx.isIncome ? Color.foAccentDark : Color.foAccent)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                // Note — tap to edit
                Button { editingField = .note } label: {
                    HStack(spacing: 4) {
                        Text(tx.note.isEmpty ? categoryDisplayName : tx.note)
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.foTextPrimary)
                            .lineLimit(1)
                        Image(systemName: "pencil.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.foTextSecondary.opacity(0.45))
                    }
                }
                HStack(spacing: 6) {
                    Text(tx.date.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption).foregroundStyle(Color.foTextSecondary)
                    if let t = tx.time {
                        Text(t).font(.caption).foregroundStyle(Color.foTextSecondary)
                    }
                    Text(categoryDisplayName)
                        .font(.caption).foregroundStyle(Color.foTextSecondary)
                    // Income / expense toggle
                    Button { tx.isIncome.toggle() } label: {
                        Image(systemName: tx.isIncome ? "arrow.down.left" : "arrow.up.right")
                            .font(.caption2)
                            .foregroundStyle(tx.isIncome ? Color.foAccentDark : Color.foPrimary)
                    }
                }
            }

            Spacer()

            // Amount — tap to edit
            Button { editingField = .amount } label: {
                HStack(spacing: 2) {
                    Text("\(tx.isIncome ? "+" : "-")\(tx.currency == "CNY" ? "¥" : "$")\(tx.amount.foFormatted())")
                        .font(.subheadline.bold())
                        .foregroundStyle(tx.isIncome ? Color.foAccentDark : Color.foPrimary)
                    Image(systemName: "pencil.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.foTextSecondary.opacity(0.45))
                }
            }
        }
        .padding(14)
        .background(Color.foCard)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .sheet(item: $editingField) { field in
            FOFieldPickerSheet(field: field, tx: $tx, tokens: tokens)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var categoryIcon: String {
        switch tx.category {
        case .food:          return "fork.knife"
        case .transport:     return "car.fill"
        case .shopping:      return "bag.fill"
        case .entertainment: return "gamecontroller.fill"
        case .medical:       return "cross.fill"
        case .housing:       return "house.fill"
        case .education:     return "book.fill"
        case .other:         return "creditcard.fill"
        }
    }

    private var categoryDisplayName: String { categoryName(tx.category) }

    private func categoryName(_ cat: FOTransactionCategory) -> String {
        switch cat {
        case .food:          return "餐饮"
        case .transport:     return "交通"
        case .shopping:      return "购物"
        case .entertainment: return "娱乐"
        case .medical:       return "医疗"
        case .housing:       return "住房"
        case .education:     return "教育"
        case .other:         return "其他"
        }
    }
}

// MARK: - Field Picker Sheet

private struct FOFieldPickerSheet: View {
    let field: FOReviewCard.FieldKind
    @Binding var tx: FOParsedTransaction
    let tokens: [String]

    @State private var inputText: String = ""
    @Environment(\.dismiss) var dismiss

    /// For amount: numeric tokens first. For note: time|merchant lines split into merchant chip + raw chip.
    private var displayTokens: [(label: String, value: String)] {
        switch field {
        case .amount:
            let withDigit = tokens.filter { $0.contains(where: \.isNumber) }
            let noDigit   = tokens.filter { !$0.contains(where: \.isNumber) }
            return (withDigit + noDigit).map { t in
                let cleaned = t
                    .replacingOccurrences(of: "-", with: "")
                    .replacingOccurrences(of: "¥", with: "")
                    .replacingOccurrences(of: "\u{FFE5}", with: "")
                    .replacingOccurrences(of: "$", with: "")
                    .trimmingCharacters(in: .whitespaces)
                return (label: t, value: cleaned)
            }
        case .note:
            var result: [(String, String)] = []
            for t in tokens {
                if let (_, merchant) = FOTransactionParser.splitTimeAndMerchant(from: t) {
                    result.append((label: merchant, value: merchant))
                    result.append((label: t, value: t))
                } else {
                    result.append((label: t, value: t))
                }
            }
            return result
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(field == .note ? "修改备注" : "修改金额")
                    .font(.headline).foregroundStyle(Color.foTextPrimary)
                Spacer()
                Button("确认") { apply() }
                    .font(.subheadline.bold()).foregroundStyle(Color.foPrimary)
            }
            .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 12)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    TextField(field == .note ? "输入备注…" : "输入金额…", text: $inputText)
                        .font(.body)
                        .keyboardType(field == .amount ? .decimalPad : .default)
                    if !inputText.isEmpty {
                        Button { inputText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Color.foTextSecondary)
                        }
                    }
                }
                .padding(12)
                .background(Color.foCard)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 8) {
                    Text("从识别结果中选择")
                        .font(.caption.bold())
                        .foregroundStyle(Color.foTextSecondary)
                        .padding(.horizontal, 16)

                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 90), spacing: 8)],
                            spacing: 8
                        ) {
                            ForEach(Array(displayTokens.enumerated()), id: \.offset) { _, pair in
                                let isSelected = inputText == pair.value
                                let accent: Color = field == .amount ? .foPrimary : .foAccentDark
                                Button { inputText = pair.value } label: {
                                    Text(pair.label)
                                        .font(.caption)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 10).padding(.vertical, 8)
                                        .frame(maxWidth: .infinity)
                                        .background(isSelected ? accent.opacity(0.15) : Color.foCard)
                                        .foregroundStyle(isSelected ? accent : Color.foTextPrimary)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .strokeBorder(isSelected ? accent : Color.foBorder,
                                                              lineWidth: isSelected ? 1.5 : 1)
                                        )
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 32)
                    }
                }
            }
            .padding(.top, 14)
        }
        .background(Color.foBackground)
        .onAppear {
            switch field {
            case .note:   inputText = tx.note
            case .amount: inputText = tx.amount.foFormatted()
            }
        }
    }

    private func apply() {
        switch field {
        case .note:
            tx.note = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        case .amount:
            let cleaned = inputText
                .replacingOccurrences(of: "¥", with: "")
                .replacingOccurrences(of: "\u{FFE5}", with: "")
                .replacingOccurrences(of: "$", with: "")
                .replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: "+", with: "")
                .replacingOccurrences(of: ",", with: "")
                .trimmingCharacters(in: .whitespaces)
            if let v = Decimal(string: cleaned), v > 0 { tx.amount = v }
        }
        dismiss()
    }
}
