import Foundation
import CoreGraphics

/// 从 OCR 识别的文本行中解析出交易候选项
struct FOParsedTransaction: Identifiable {
    let id = UUID()
    var amount: Decimal
    var isIncome: Bool
    var category: FOTransactionCategory
    var note: String
    var date: Date
    var time: String?       // "HH:mm" extracted from detail line (e.g. "16:21 | 北京世纪金源停车场")
    var currency: String
    var confidence: Double  // 0.0 ~ 1.0，解析可信度
}

enum FOTransactionParser {

    private struct FOOCRBlock {
        let rows: [FOOCRRow]
        let sectionDate: Date?
    }

    private struct FOOCRRow {
        let lines: [FOOCRTextLine]

        var text: String {
            lines.map(\.trimmedText)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }

        var leftText: String {
            lines
                .filter { $0.minX < 0.72 }
                .map(\.trimmedText)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }

        var rightText: String {
            lines
                .filter { $0.minX >= 0.72 || $0.maxX > 0.82 }
                .map(\.trimmedText)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }

        var minY: CGFloat {
            lines.map(\.boundingBox.minY).min() ?? 0
        }

        var maxY: CGFloat {
            lines.map(\.boundingBox.maxY).max() ?? 0
        }

        var midY: CGFloat {
            (minY + maxY) / 2
        }

        var averageHeight: CGFloat {
            let totalHeight = lines.reduce(CGFloat.zero) { $0 + $1.height }
            return totalHeight / CGFloat(max(lines.count, 1))
        }
    }

    // MARK: - Public API

    static func parse(lines: [String]) -> [FOParsedTransaction] {
        let positionedLines = syntheticLines(from: lines)
        return parse(lines: positionedLines)
    }

    static func parse(lines: [FOOCRTextLine]) -> [FOParsedTransaction] {
        var results: [FOParsedTransaction] = []

        let rows = groupRows(from: lines)
        let blocks = splitIntoBlocks(rows: rows)
        for block in blocks {
            if let tx = parseBlock(block) {
                results.append(tx)
            }
        }

        return results
    }

    // MARK: - Block Splitting

    private static func syntheticLines(from lines: [String]) -> [FOOCRTextLine] {
        let baseYStart: CGFloat = 0.95
        let step: CGFloat = 0.05

        return lines.enumerated().map { index, line in
            let y = max(0.02, baseYStart - CGFloat(index) * step)
            return FOOCRTextLine(
                text: line,
                boundingBox: CGRect(x: 0.1, y: y, width: 0.8, height: 0.03)
            )
        }
    }

    private static func groupRows(from lines: [FOOCRTextLine]) -> [FOOCRRow] {
        let normalizedLines = lines
            .map { FOOCRTextLine(text: $0.trimmedText, boundingBox: $0.boundingBox) }
            .filter { !$0.trimmedText.isEmpty }
            .sorted {
                if abs($0.midY - $1.midY) > 0.012 {
                    return $0.midY > $1.midY
                }
                return $0.minX < $1.minX
            }

        var rows: [[FOOCRTextLine]] = []

        for line in normalizedLines {
            if let lastIndex = rows.indices.last {
                let lastRow = rows[lastIndex]
                let rowMidY = lastRow.reduce(CGFloat.zero) { $0 + $1.midY } / CGFloat(lastRow.count)
                let rowHeight = max(lastRow.map(\.height).max() ?? 0.02, 0.02)
                let threshold = max(rowHeight * 0.75, 0.018)

                if abs(line.midY - rowMidY) <= threshold {
                    rows[lastIndex].append(line)
                    continue
                }
            }

            rows.append([line])
        }

        return rows.map { rowLines in
            FOOCRRow(lines: rowLines.sorted { $0.minX < $1.minX })
        }
    }

    /// 按视觉相邻行切分独立块，每个块对应一条交易明细
    ///
    /// 微信账单结构：每笔交易左侧有一个小 ICON（minX < 0.10，1-2字符），
    /// ICON 与同行的类别文字和金额处于同一视觉行。
    /// 遇到 ICON 行时保存前一笔，并把 ICON 去掉后把剩余内容放入新块。
    private static func splitIntoBlocks(rows: [FOOCRRow]) -> [FOOCRBlock] {
        var blocks: [FOOCRBlock] = []
        var current: [FOOCRRow] = []
        var currentSectionDate: Date?

        for row in rows {
            let text = row.text
            guard !text.isEmpty else { continue }

            // Section date headers (e.g. "5月4日 昨天")
            if let sectionDate = extractSectionDate(from: text) {
                if !current.isEmpty {
                    blocks.append(FOOCRBlock(rows: current, sectionDate: currentSectionDate))
                    current = []
                }
                currentSectionDate = sectionDate
                continue
            }

            // Skip pure UI chrome / summary lines
            if isLikelySummaryLine(text) {
                if !current.isEmpty {
                    blocks.append(FOOCRBlock(rows: current, sectionDate: currentSectionDate))
                    current = []
                }
                continue
            }

            // ICON row = leftmost token minX < 0.10 and ≤3 chars.
            // The ICON is on the same visual row as the category label and amount
            // (e.g. ["用", "交通", "-25.50"]).  We start a new transaction block here,
            // but keep the non-icon tokens so the category and amount are preserved.
            if isIconRow(row) {
                if !current.isEmpty {
                    blocks.append(FOOCRBlock(rows: current, sectionDate: currentSectionDate))
                    current = []
                }
                // Strip just the icon token; keep category + amount tokens
                let stripped = stripIconToken(from: row)
                if !stripped.lines.isEmpty && !isLikelySummaryLine(stripped.text) {
                    current.append(stripped)
                }
                continue
            }

            if current.isEmpty {
                current.append(row)
                continue
            }

            // Large vertical gap → new block
            if let previous = current.last, isFarApart(row, from: previous) {
                blocks.append(FOOCRBlock(rows: current, sectionDate: currentSectionDate))
                current = [row]
            } else {
                current.append(row)
            }
        }

        if !current.isEmpty { blocks.append(FOOCRBlock(rows: current, sectionDate: currentSectionDate)) }
        return blocks.filter { !$0.rows.isEmpty }
    }

    /// 判断是否是左侧 ICON 行（微信账单分类图标的 OCR 残影）
    private static func isIconRow(_ row: FOOCRRow) -> Bool {
        guard let leftmost = row.lines.min(by: { $0.minX < $1.minX }) else { return false }
        let text = leftmost.trimmedText
        return leftmost.minX < 0.10 && text.count <= 3 && !containsAmount(text)
    }

    /// 去掉 ICON token，保留同行的类别文字和金额
    private static func stripIconToken(from row: FOOCRRow) -> FOOCRRow {
        let kept = row.lines.filter { line in
            !(line.minX < 0.10 && line.trimmedText.count <= 3 && !containsAmount(line.trimmedText))
        }
        return FOOCRRow(lines: kept)
    }

    // MARK: - Block Parsing

    private static func parseBlock(_ block: FOOCRBlock) -> FOParsedTransaction? {
        let filteredBlock = block.rows.filter { !isLikelySummaryLine($0.text) }
        let text = filteredBlock.map(\.text).joined(separator: " ")

        guard let amount = extractAmount(from: text) else { return nil }
        guard isLikelyTransactionBlock(filteredBlock, amount: amount) else { return nil }

        let isIncome = detectIncome(text: text)
        let category = detectCategory(text: text)
        let date = extractDate(from: text) ?? block.sectionDate ?? Date()
        let note = extractNote(block: filteredBlock, amount: amount)
        let time = extractTime(block: filteredBlock)
        let currency = text.contains("$") || text.contains("USD") ? "USD" : "CNY"
        let confidence = computeConfidence(text: text, amount: amount, date: containsExplicitDate(text) || block.sectionDate != nil)

        return FOParsedTransaction(
            amount: amount,
            isIncome: isIncome,
            category: category,
            note: note,
            date: date,
            time: time,
            currency: currency,
            confidence: confidence
        )
    }

    // MARK: - Amount Extraction

    private static let amountRegexes: [NSRegularExpression] = [
        // ¥1,234.56 / ¥1234.56 / ¥12.5
        try! NSRegularExpression(pattern: #"[¥￥]\s*(\d{1,3}(?:[,，]\d{3})*(?:[.．]\d{1,2})?|\d+(?:[.．]\d{1,2})?)"#),
        // $123.45
        try! NSRegularExpression(pattern: #"\$\s*(\d+(?:\.\d{1,2})?)"#),
        // -123.45 / +123.45 （带符号纯数字）
        try! NSRegularExpression(pattern: #"(?<![.\d])([+-]?\d{1,6}(?:[,，]\d{3})*(?:[.．]\d{1,2}))(?![.\d])"#),
        // 支出/收入后跟数字：支出 88.00
        try! NSRegularExpression(pattern: #"(?:支出|收入|消费|转账|金额|付款)[：:\s]*(\d+(?:[.．]\d{1,2})?)"#),
    ]

    static func extractAmount(from text: String) -> Decimal? {
        for regex in amountRegexes {
            let range = NSRange(text.startIndex..., in: text)
            if let match = regex.firstMatch(in: text, range: range),
               match.numberOfRanges > 1,
               let captureRange = Range(match.range(at: 1), in: text) {
                let raw = String(text[captureRange])
                    .replacingOccurrences(of: ",", with: "")
                    .replacingOccurrences(of: "，", with: "")
                    .replacingOccurrences(of: "．", with: ".")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
                if let value = Decimal(string: raw), value > 0 {
                    return value
                }
            }
        }
        return nil
    }

    private static func containsAmount(_ text: String) -> Bool {
        extractAmount(from: text) != nil
    }

    private static func isPrimaryTransactionRow(_ row: FOOCRRow) -> Bool {
        let leftText = row.leftText.isEmpty ? row.text : row.leftText
        let rightText = row.rightText.isEmpty ? row.text : row.rightText

        return containsAmount(rightText) && isMerchantLikeLine(leftText, amount: extractAmount(from: rightText) ?? 0)
    }

    private static func isSingleRowTransactionRow(_ row: FOOCRRow) -> Bool {
        let leftText = row.leftText.isEmpty ? row.text : row.leftText
        let rightText = row.rightText.isEmpty ? row.text : row.rightText
        guard let amount = extractAmount(from: rightText) else { return false }
        guard !isLikelySummaryLine(row.text) else { return false }

        let hasLeftContent = containsMerchantLikeContent(leftText, amount: amount)
        let hasDetailHint = hasTime(row.text) || detailKeywords.contains(where: { row.text.contains($0) }) || row.text.contains("|")

        return hasLeftContent && hasDetailHint
    }

    private static func startsNewTransaction(_ row: FOOCRRow, after current: [FOOCRRow]) -> Bool {
        guard !current.isEmpty else { return false }
        guard current.contains(where: { containsAmount($0.text) }) else { return false }

        let candidate = row.leftText.isEmpty ? row.text : row.leftText
        return looksLikeMerchantHeader(candidate)
    }

    private static func looksLikeMerchantHeader(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard !containsAmount(trimmed) else { return false }
        guard !isLikelySummaryLine(trimmed) else { return false }
        guard !hasTime(trimmed) else { return false }

        let lettersOrChineseCount = trimmed.unicodeScalars.filter {
            CharacterSet.letters.contains($0) || ($0.value >= 0x4E00 && $0.value <= 0x9FFF)
        }.count
        return lettersOrChineseCount >= 2
    }

    private static func containsMerchantLikeContent(_ text: String, amount: Decimal) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard !containsAmount(trimmed) else { return false }
        guard !isLikelySummaryLine(trimmed) else { return false }

        let amountString = amount.foFormatted()
        guard !trimmed.contains(amountString) else { return false }

        let lettersOrChineseCount = trimmed.unicodeScalars.filter {
            CharacterSet.letters.contains($0) || ($0.value >= 0x4E00 && $0.value <= 0x9FFF)
        }.count
        return lettersOrChineseCount >= 2
    }

    private static func isFarApart(_ current: FOOCRRow, from previous: FOOCRRow) -> Bool {
        let gap = previous.minY - current.maxY
        let threshold = max(previous.averageHeight, current.averageHeight) * 1.8
        return gap > threshold
    }

    private static let summaryKeywords = [
        "总支出", "总收入", "收入汇总", "支出汇总", "共", "笔", "账单", "全部交易", "筛选", "按时间", "月账单"
    ]

    private static let detailKeywords = [
        "零钱", "银行卡", "微信支付", "支付宝", "云闪付", "商户", "交易", "付款方式", "收款方", "对方", "已支付", "已收款", "退款"
    ]

    private static let weekdayKeywords = ["周一", "周二", "周三", "周四", "周五", "周六", "周日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六", "星期日"]

    private static func isLikelySummaryLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        if extractSectionDate(from: trimmed) != nil {
            return true
        }

        if weekdayKeywords.contains(where: { trimmed.contains($0) }) {
            return true
        }

        if summaryKeywords.contains(where: { trimmed.contains($0) }) && !hasTime(trimmed) {
            return true
        }

        if matches(#"^\d{1,2}月\d{1,2}日$"#, in: trimmed) ||
            matches(#"^\d{4}[/-]\d{1,2}[/-]\d{1,2}$"#, in: trimmed) ||
            matches(#"^\d{1,2}/\d{1,2}$"#, in: trimmed) ||
            matches(#"^\d{1,2}月\d{1,2}日\s+(周|星期).+$"#, in: trimmed) {
            return true
        }

        if matches(#"^共\d+笔.*$"#, in: trimmed) || matches(#"^(收入|支出)[:：].*$"#, in: trimmed) {
            return true
        }

        // Section day summary sub-rows: "出 328.56" / "入 0.00" / "124.50" alone
        if matches(#"^[出入]\s*\d+(?:[.,]\d{1,2})?$"#, in: trimmed) {
            return true
        }

        // Bare amount-only row with no merchant/category context (section total)
        if matches(#"^\d{1,6}(?:[.,]\d{1,2})?$"#, in: trimmed) {
            return true
        }

        if lower == "wechat pay" || lower == "alipay" {
            return true
        }

        return false
    }

    private static func extractSectionDate(from text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if matches(#"^\d{1,2}月\d{1,2}日\s*(今天|昨天|前天|周.|星期.)?.*(出|入|共)?"#, in: trimmed) {
            return extractDate(from: trimmed)
        }

        return nil
    }

    private static func isLikelyTransactionBlock(_ block: [FOOCRRow], amount: Decimal) -> Bool {
        guard !block.isEmpty else { return false }

        if block.count == 1, let row = block.first, isSingleRowTransactionRow(row) {
            return true
        }

        let meaningfulLines = block.filter { !$0.text.isEmpty }

        // Must have an amount somewhere in the block
        guard meaningfulLines.contains(where: { containsAmount($0.text) }) else { return false }

        // Must have at least one non-amount line that looks like a label/merchant/category
        let hasLabel = meaningfulLines.contains { row in
            let t = row.leftText.isEmpty ? row.text : row.leftText
            return !containsAmount(t) && !t.isEmpty
        }
        guard hasLabel else { return false }


        let merged = meaningfulLines.map(\.text).joined(separator: " ")
        guard !matches(#"^(总支出|总收入|收入汇总|支出汇总).*$"#, in: merged) else { return false }

        return true
    }

    private static func isMerchantLikeLine(_ text: String, amount: Decimal) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard !containsAmount(trimmed) else { return false }
        guard !isLikelySummaryLine(trimmed) else { return false }
        guard !hasTime(trimmed) else { return false }

        let amountString = amount.foFormatted()
        guard !trimmed.contains(amountString) else { return false }

        let lettersOrChineseCount = trimmed.unicodeScalars.filter {
            CharacterSet.letters.contains($0) || ($0.value >= 0x4E00 && $0.value <= 0x9FFF)
        }.count
        return lettersOrChineseCount >= 2
    }

    private static func isDetailLikeLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard !isLikelySummaryLine(trimmed) else { return false }
        guard !matches(#"^[-+]?\s*[¥￥$]?\d"#, in: trimmed) else { return false }

        return hasTime(trimmed) || detailKeywords.contains(where: { trimmed.contains($0) })
    }

    private static func hasTime(_ text: String) -> Bool {
        matches(#"\b\d{1,2}:\d{2}\b"#, in: text)
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    // MARK: - Income / Expense Detection

    private static let incomeKeywords = ["收入", "退款", "退钱", "到账", "工资", "奖金", "红包收", "transfer in", "refund", "income"]
    private static let expenseKeywords = ["支出", "消费", "付款", "转账", "缴费", "购买", "扣款", "付出", "expense", "payment", "paid"]

    static func detectIncome(text: String) -> Bool {
        let lower = text.lowercased()
        let incomeScore = incomeKeywords.filter { lower.contains($0) }.count
        let expenseScore = expenseKeywords.filter { lower.contains($0) }.count
        // 有明确收入关键词且多于支出关键词时判为收入
        if incomeScore > expenseScore { return true }
        // 带 + 号
        if text.contains("+") && !text.contains("-") { return true }
        return false
    }

    // MARK: - Category Detection

    private static let categoryKeywords: [(FOTransactionCategory, [String])] = [
        (.food,          ["餐", "饭", "食", "外卖", "咖啡", "奶茶", "饮料", "麦当劳", "肯德基", "星巴克", "美团", "饿了么", "food", "restaurant", "cafe"]),
        (.transport,     ["滴滴", "出行", "地铁", "公交", "打车", "加油", "停车", "高铁", "机票", "火车", "交通", "uber", "taxi", "transport", "gas"]),
        (.shopping,      ["购物", "淘宝", "天猫", "京东", "拼多多", "超市", "商场", "amazon", "shop", "mall", "store"]),
        (.entertainment, ["电影", "游戏", "娱乐", "ktv", "旅游", "票", "演出", "music", "game", "movie", "travel"]),
        (.medical,       ["医院", "药", "诊所", "医疗", "挂号", "体检", "medical", "pharmacy", "hospital"]),
        (.housing,       ["房租", "物业", "水电", "燃气", "宽带", "房贷", "rent", "utility", "housing"]),
        (.education,     ["学费", "培训", "书", "课程", "教育", "education", "tuition", "course"]),
    ]

    static func detectCategory(text: String) -> FOTransactionCategory {
        let lower = text.lowercased()
        var best: (FOTransactionCategory, Int) = (.other, 0)
        for (cat, keywords) in categoryKeywords {
            let score = keywords.filter { lower.contains($0) }.count
            if score > best.1 { best = (cat, score) }
        }
        return best.0
    }

    // MARK: - Date Extraction

    private static let dateRegexes: [(NSRegularExpression, String)] = [
        (try! NSRegularExpression(pattern: #"(\d{4})[/-年](\d{1,2})[/-月](\d{1,2})[日]?"#), "yMd"),
        (try! NSRegularExpression(pattern: #"(\d{2})[/-](\d{1,2})[/-](\d{1,2})"#),          "yMd_short"),
        (try! NSRegularExpression(pattern: #"(\d{1,2})月(\d{1,2})日"#),                       "Md"),
        (try! NSRegularExpression(pattern: #"(\d{1,2})/(\d{1,2})"#),                          "Md_slash"),
    ]

    static func extractDate(from text: String) -> Date? {
        let calendar = Calendar.current
        let now = Date()
        let range = NSRange(text.startIndex..., in: text)
        let currentYear = calendar.component(.year, from: now)

        for (regex, kind) in dateRegexes {
            guard let match = regex.firstMatch(in: text, range: range) else { continue }
            switch kind {
            case "yMd":
                if match.numberOfRanges >= 4,
                   let r1 = Range(match.range(at: 1), in: text),
                   let r2 = Range(match.range(at: 2), in: text),
                   let r3 = Range(match.range(at: 3), in: text),
                   let year = Int(text[r1]), let month = Int(text[r2]), let day = Int(text[r3]) {
                    return calendar.date(from: DateComponents(year: year, month: month, day: day))
                }
            case "yMd_short":
                if match.numberOfRanges >= 4,
                   let r1 = Range(match.range(at: 1), in: text),
                   let r2 = Range(match.range(at: 2), in: text),
                   let r3 = Range(match.range(at: 3), in: text),
                   let y = Int(text[r1]), let month = Int(text[r2]), let day = Int(text[r3]) {
                    let year = y < 100 ? 2000 + y : y
                    return calendar.date(from: DateComponents(year: year, month: month, day: day))
                }
            case "Md", "Md_slash":
                if match.numberOfRanges >= 3,
                   let r1 = Range(match.range(at: 1), in: text),
                   let r2 = Range(match.range(at: 2), in: text),
                   let month = Int(text[r1]), let day = Int(text[r2]) {
                    return calendar.date(from: DateComponents(year: currentYear, month: month, day: day))
                }
            default: break
            }
        }
        return nil
    }

    private static func containsExplicitDate(_ text: String) -> Bool {
        extractDate(from: text) != nil
    }

    // MARK: - Note Extraction

    private static let timeMerchantRegex = try! NSRegularExpression(pattern: #"^(\d{1,2}:\d{2})\s*[|｜]\s*(.+)$"#)

    /// Parses "HH:mm | merchant" style detail lines. Returns (time, merchant) or nil.
    static func splitTimeAndMerchant(from text: String) -> (time: String, merchant: String)? {
        let nsRange = NSRange(text.startIndex..., in: text)
        guard let m = timeMerchantRegex.firstMatch(in: text, range: nsRange),
              m.numberOfRanges >= 3,
              let r1 = Range(m.range(at: 1), in: text),
              let r2 = Range(m.range(at: 2), in: text) else { return nil }
        let merchant = String(text[r2]).trimmingCharacters(in: .whitespaces)
        guard !merchant.isEmpty else { return nil }
        return (String(text[r1]), merchant)
    }

    private static func extractNote(block: [FOOCRRow], amount: Decimal) -> String {
        let amountStr = amount.foFormatted()

        // Priority 1: merchant name from "HH:mm | merchant" detail lines
        for row in block {
            if let (_, merchant) = splitTimeAndMerchant(from: row.text), merchant.count >= 2 {
                return String(merchant.prefix(50))
            }
        }

        // Priority 2: first semantic row without time
        for row in block {
            let trimmed = (row.leftText.isEmpty ? row.text : row.leftText).trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 2 else { continue }
            guard !trimmed.hasPrefix(amountStr) else { continue }
            guard extractAmount(from: trimmed) == nil || trimmed.count > 10 else { continue }
            guard !isLikelySummaryLine(trimmed) else { continue }
            guard !hasTime(trimmed) else { continue }
            return String(trimmed.prefix(30))
        }
        return ""
    }

    private static func extractTime(block: [FOOCRRow]) -> String? {
        for row in block {
            if let (t, _) = splitTimeAndMerchant(from: row.text) { return t }
        }
        return nil
    }

    // MARK: - Confidence

    private static func computeConfidence(text: String, amount: Decimal, date: Bool) -> Double {
        var score = 0.5
        if date { score += 0.2 }
        if text.contains("¥") || text.contains("￥") || text.contains("$") { score += 0.15 }
        if detectCategory(text: text) != .other { score += 0.1 }
        if !detectIncome(text: text) { score += 0.05 } // 支出更常见
        return min(score, 1.0)
    }
}
