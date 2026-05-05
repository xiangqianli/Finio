import SwiftUI
import PhotosUI
import SwiftData
import Vision

// MARK: - Main Smart Import View

struct FOSmartImportView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss)      private var dismiss

    struct FOManualAssemblyInput {
        let image: UIImage
        let lines: [FOOCRTextLine]
        let isFallback: Bool
    }

    enum Phase {
        case idle
        case editing(UIImage)          // region select + mosaic
        case scanning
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
                    FOImportIdleView { image in
                        withAnimation { phase = .editing(image) }
                    }
                case .editing(let image):
                    FOImageEditorView(image: image) { croppedImage in
                        Task { await runOCR(on: croppedImage) }
                    } onCancel: {
                        phase = .idle
                    }
                case .scanning:
                    scanningView
                case .assembling(let input):
                    FOBlockAssemblyView(image: input.image, lines: input.lines, isFallback: input.isFallback) { record in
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
        await MainActor.run { phase = .scanning }
        guard let cgImage = image.cgImage else {
            await MainActor.run { errorMessage = "图片无法处理，请重试" }
            return
        }
        do {
            let ocrLines = try await FOOCRService.shared.recognize(cgImage: cgImage)
            let normalizedLines = ocrLines.filter { !$0.trimmedText.isEmpty }
            let fallback = FOTransactionParser.parse(lines: normalizedLines).isEmpty
            await MainActor.run {
                if normalizedLines.isEmpty {
                    errorMessage = "未识别到文字，请尝试更清晰的截图"
                } else {
                    phase = .assembling(FOManualAssemblyInput(image: image, lines: normalizedLines, isFallback: fallback))
                }
            }
        } catch {
            await MainActor.run { errorMessage = error.localizedDescription }
        }
    }
}

// MARK: - Idle (image picker)

private struct FOImportIdleView: View {
    let onImagePicked: (UIImage) -> Void
    @State private var selectedItem: PhotosPickerItem? = nil

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                FOGradient.hero
                VStack(spacing: 12) {
                    Image(systemName: "doc.viewfinder.fill")
                        .font(.system(size: 52)).foregroundStyle(.white)
                    Text("从截图识别交易")
                        .font(.title2.bold()).foregroundStyle(.white)
                    Text("选择截图后可框选识别区域、添加马赛克\n然后点击识别文字快速录入")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 40)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .padding(16)

            VStack(alignment: .leading, spacing: 12) {
                Text("三步完成录入").font(.headline).foregroundStyle(Color.foTextPrimary)
                FOImportTipRow(icon: "crop",              title: "框选区域",   desc: "圈出账单金额区域，屏蔽隐私信息")
                FOImportTipRow(icon: "text.viewfinder",   title: "自动识别",   desc: "AI 提取金额、日期、商户等信息")
                FOImportTipRow(icon: "hand.tap.fill",     title: "点选拼接",   desc: "点击文字块快速组合成交易记录")
            }
            .padding(16)
            .background(Color.foCard)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
            .padding(.horizontal, 16)

            Spacer()

            PhotosPicker(selection: $selectedItem, matching: .images) {
                HStack(spacing: 10) {
                    Image(systemName: "photo.fill")
                    Text("选择截图").font(.subheadline.bold())
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 16)
                .background(FOGradient.primary)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 16)
            }
            .onChange(of: selectedItem) { _, item in
                guard let item else { return }
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else { return }
                    await MainActor.run { onImagePicked(image) }
                }
            }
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

    // Crop rect in unit coordinates (0…1)
    @State private var cropRect: CGRect = CGRect(x: 0.05, y: 0.05, width: 0.90, height: 0.90)
    // Mosaic tiles: each is a unit-coord rect
    @State private var mosaicRects: [CGRect] = []
    @State private var mode: EditorMode = .crop
    @State private var dragStart: CGPoint? = nil
    @State private var currentMosaic: CGRect? = nil

    enum EditorMode { case crop, mosaic }

    var body: some View {
        VStack(spacing: 0) {
            // Mode toggle
            Picker("", selection: $mode) {
                Text("框选识别区域").tag(EditorMode.crop)
                Text("添加马赛克").tag(EditorMode.mosaic)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Color.foBackground)

            // Image canvas
            GeometryReader { geo in
                let size = geo.size
                ZStack {
                    Image(uiImage: image)
                        .resizable().scaledToFit()
                        .frame(width: size.width, height: size.height)

                    // Dim overlay outside crop rect
                    CropDimOverlay(cropRect: cropRect, size: size)

                    // Mosaic overlays (blurred tiles)
                    ForEach(Array(mosaicRects.enumerated()), id: \.offset) { _, rect in
                        MosaicTile(image: image, unitRect: rect, canvasSize: size)
                    }
                    if let cur = currentMosaic {
                        Rectangle()
                            .fill(Color.black.opacity(0.35))
                            .frame(width: cur.width * size.width, height: cur.height * size.height)
                            .position(x: (cur.midX) * size.width, y: (1 - cur.midY) * size.height)
                    }

                    // Crop handles
                    if mode == .crop {
                        CropHandleOverlay(cropRect: $cropRect, size: size)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { val in
                            guard mode == .mosaic else { return }
                            let start = dragStart ?? val.startLocation
                            dragStart = start
                            let minX = min(start.x, val.location.x) / size.width
                            let minY = min(start.y, val.location.y) / size.height
                            let w    = abs(val.location.x - start.x) / size.width
                            let h    = abs(val.location.y - start.y) / size.height
                            currentMosaic = CGRect(x: minX, y: minY, width: max(w, 0.01), height: max(h, 0.01))
                        }
                        .onEnded { _ in
                            guard mode == .mosaic else { return }
                            if let r = currentMosaic { mosaicRects.append(r) }
                            currentMosaic = nil; dragStart = nil
                        }
                )
            }
            .background(Color.black)

            // Hint
            Text(mode == .crop ? "拖动边框调整识别区域" : "在需要遮盖的区域画矩形")
                .font(.caption).foregroundStyle(Color.foTextSecondary)
                .padding(.vertical, 8)

            // Action bar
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

    private func confirmAndProcess() {
        // Render image with mosaic applied, then crop
        let renderer = UIGraphicsImageRenderer(size: image.size)
        let processed = renderer.image { ctx in
            image.draw(at: .zero)
            for rect in mosaicRects {
                let px = CGRect(
                    x: rect.minX * image.size.width,
                    y: rect.minY * image.size.height,
                    width: rect.width * image.size.width,
                    height: rect.height * image.size.height
                )
                ctx.cgContext.setFillColor(UIColor.black.cgColor)
                ctx.cgContext.fill(px)
            }
        }
        // Crop to selected region
        let cr = CGRect(
            x: cropRect.minX * processed.size.width,
            y: cropRect.minY * processed.size.height,
            width: cropRect.width * processed.size.width,
            height: cropRect.height * processed.size.height
        )
        if let cgCropped = processed.cgImage?.cropping(to: cr) {
            let cropped = UIImage(cgImage: cgCropped, scale: processed.scale, orientation: processed.imageOrientation)
            onConfirm(cropped)
        } else {
            onConfirm(processed)
        }
    }
}

// Dim overlay with transparent crop rect
private struct CropDimOverlay: View {
    let cropRect: CGRect
    let size: CGSize
    var body: some View {
        Canvas { ctx, sz in
            var full = Path(CGRect(origin: .zero, size: sz))
            let cut = Path(CGRect(
                x: cropRect.minX * sz.width,
                y: cropRect.minY * sz.height,
                width: cropRect.width * sz.width,
                height: cropRect.height * sz.height
            ))
            full.addPath(cut)
            ctx.fill(full, with: .color(.black.opacity(0.45)), style: FillStyle(eoFill: true))
            ctx.stroke(cut, with: .color(Color.foPrimary), lineWidth: 2)
        }
        .allowsHitTesting(false)
    }
}

// Draggable crop handles
private struct CropHandleOverlay: View {
    @Binding var cropRect: CGRect
    let size: CGSize

    var body: some View {
        ZStack {
            // Drag edges via 4 corner handles
            ForEach(Corner.allCases, id: \.self) { corner in
                Circle().fill(Color.white).frame(width: 20, height: 20)
                    .shadow(radius: 2)
                    .position(cornerPosition(corner))
                    .gesture(DragGesture().onChanged { val in dragCorner(corner, to: val.location) })
            }
        }
        .allowsHitTesting(true)
    }

    enum Corner: CaseIterable { case tl, tr, bl, br }

    private func cornerPosition(_ c: Corner) -> CGPoint {
        switch c {
        case .tl: return CGPoint(x: cropRect.minX * size.width, y: cropRect.minY * size.height)
        case .tr: return CGPoint(x: cropRect.maxX * size.width, y: cropRect.minY * size.height)
        case .bl: return CGPoint(x: cropRect.minX * size.width, y: cropRect.maxY * size.height)
        case .br: return CGPoint(x: cropRect.maxX * size.width, y: cropRect.maxY * size.height)
        }
    }

    private func dragCorner(_ c: Corner, to pt: CGPoint) {
        let nx = max(0, min(1, pt.x / size.width))
        let ny = max(0, min(1, pt.y / size.height))
        let minSize: CGFloat = 0.1
        switch c {
        case .tl:
            cropRect = CGRect(x: min(nx, cropRect.maxX - minSize), y: min(ny, cropRect.maxY - minSize),
                              width: cropRect.maxX - min(nx, cropRect.maxX - minSize),
                              height: cropRect.maxY - min(ny, cropRect.maxY - minSize))
        case .tr:
            cropRect = CGRect(x: cropRect.minX, y: min(ny, cropRect.maxY - minSize),
                              width: max(nx - cropRect.minX, minSize),
                              height: cropRect.maxY - min(ny, cropRect.maxY - minSize))
        case .bl:
            cropRect = CGRect(x: min(nx, cropRect.maxX - minSize), y: cropRect.minY,
                              width: cropRect.maxX - min(nx, cropRect.maxX - minSize),
                              height: max(ny - cropRect.minY, minSize))
        case .br:
            cropRect = CGRect(x: cropRect.minX, y: cropRect.minY,
                              width: max(nx - cropRect.minX, minSize),
                              height: max(ny - cropRect.minY, minSize))
        }
    }
}

// Pixelated mosaic tile
private struct MosaicTile: View {
    let image: UIImage
    let unitRect: CGRect
    let canvasSize: CGSize

    var body: some View {
        let w = unitRect.width * canvasSize.width
        let h = unitRect.height * canvasSize.height
        Rectangle()
            .fill(Color.black.opacity(0.55))
            .frame(width: w, height: h)
            .position(x: unitRect.midX * canvasSize.width, y: unitRect.midY * canvasSize.height)
            .allowsHitTesting(false)
    }
}

// MARK: - Block Assembly View

struct FOBlockAssemblyView: View {
    let image: UIImage
    let lines: [FOOCRTextLine]
    let isFallback: Bool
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
        .onAppear { detectDateFromTokens() }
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
            case .amount:   amountToken = token
            case .note:     noteToken   = token
            case .category: catToken    = token
            }
            assignedFields[idx] = field
        }

        if let d = FOTransactionParser.extractDate(from: token) {
            detectedDate = d; dateToken = d
        }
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
