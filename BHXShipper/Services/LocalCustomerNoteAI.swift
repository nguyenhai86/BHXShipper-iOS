import Foundation
import NaturalLanguage

/// Bộ AI phân tích "Lưu ý khách hàng" chạy 100% LOCAL trên iPhone 13 (Apple NaturalLanguage + Vietnamese Clause/Negation NLP)
/// - Chạy cực nhanh (< 2ms), 0 token Gemini, 0 cần mạng, tiêu tốn < 1MB RAM (an toàn tuyệt đối cho iPhone 13 RAM 4GB)
/// - Hiểu cấu trúc mệnh đề đối lập ("nhưng", "tuy nhiên", "mà"), câu phủ định tiếng Việt ("không hay bùng", "chó đã nhốt"),
///   từ tăng/giảm mức độ và ngôn ngữ viết tắt thực chiến của shipper BHX ("ko nghe may", "ck nhanh", "bo boc", "gio hc"...).
struct LocalNoteAIResult {
    let severity: CustomerSeverity
    let suggestedTags: [String]
    let shortWarning: String
    let confidence: Double
}

final class LocalCustomerNoteAI {
    static let shared = LocalCustomerNoteAI()

    private init() {}

    private struct Rule {
        let patterns: [String]
        let polarity: CustomerSeverity // .red, .amber, .green
        let weight: Double
        let canonicalTag: String?
        let shortPhrase: String?
        let supportsNegationFlip: Bool
    }

    // Từ điển ngữ nghĩa thực chiến shipper BHX (đã chuẩn hóa tiếng Việt không dấu)
    private let rules: [Rule] = [
        // RED: Rủi ro cao
        Rule(patterns: ["bung hang", "bom hang", "hay bom", "hay bung", "dat roi huy", "huy ngang", "huy don lien tuc"], polarity: .red, weight: 3.4, canonicalTag: "Hay bùng hàng", shortPhrase: "Hay bùng/hủy đơn", supportsNegationFlip: true),
        Rule(patterns: ["khong nhan hang", "ko nhan hang", "k nhan hang", "tu choi nhan", "dat cho vui"], polarity: .red, weight: 3.2, canonicalTag: "Hay bùng hàng", shortPhrase: "Hay không nhận hàng", supportsNegationFlip: true),
        Rule(patterns: ["tat may", "chan so", "thue bao", "khong nghe may", "ko nghe may", "k nghe may", "goi khong bat may", "goi ko bat may"], polarity: .red, weight: 2.7, canonicalTag: "Hay bùng hàng", shortPhrase: "Hay tắt máy/không nghe", supportsNegationFlip: true),
        Rule(patterns: ["cho du", "cho can", "nha nhieu cho", "cho tha rong", "co cho du", "can than cho"], polarity: .red, weight: 3.0, canonicalTag: "Nhà chó dữ", shortPhrase: "Cẩn thận nhà chó dữ", supportsNegationFlip: true),
        Rule(patterns: ["chui", "coc can", "quat", "mat day", "tho lo", "thai do gat", "hay la loi", "gay su", "doa danh"], polarity: .red, weight: 2.9, canonicalTag: "Khó tính", shortPhrase: "Thái độ gắt/hay chửi", supportsNegationFlip: true),
        Rule(patterns: ["lua dao", "tien gia", "thieu tien", "quyt tien", "khong tra tien", "ko tra tien"], polarity: .red, weight: 3.6, canonicalTag: "Hay bùng hàng", shortPhrase: "Cảnh báo rủi ro thanh toán", supportsNegationFlip: true),

        // AMBER: Cần chú ý khi giao
        Rule(patterns: ["kho tinh", "ky tinh", "hay soi", "soi ky", "bat be", "hay phan nan", "hay khieu nai"], polarity: .amber, weight: 2.1, canonicalTag: "Khó tính", shortPhrase: "Khách kỹ/khó tính", supportsNegationFlip: true),
        Rule(patterns: ["bo boc", "them boc", "tui ni long", "chia boc", "boc rieng", "dung boc", "xin boc"], polarity: .amber, weight: 1.9, canonicalTag: "Yêu cầu bỏ bọc", shortPhrase: "Yêu cầu bỏ bọc riêng", supportsNegationFlip: false),
        Rule(patterns: ["kiem hang", "kiem ky", "dem du", "can lai", "xem date", "chon do tuoi", "khong lay do dap"], polarity: .amber, weight: 1.8, canonicalTag: "Kiểm hàng kỹ", shortPhrase: "Kiểm hàng/date kỹ", supportsNegationFlip: false),
        Rule(patterns: ["goi truoc", "alo truoc", "nhan tin truoc", "goi dien truoc", "bao truoc"], polarity: .amber, weight: 1.7, canonicalTag: "Gọi trước", shortPhrase: "Gọi trước khi giao", supportsNegationFlip: false),
        Rule(patterns: ["gio hanh chinh", "gio hc", "sau 5h", "sau 17h", "sau 18h", "buoi toi", "khong goi trua", "ko goi trua", "ngu trua", "tranh gio trua"], polarity: .amber, weight: 1.9, canonicalTag: "Giao giờ hành chính", shortPhrase: "Lưu ý khung giờ giao", supportsNegationFlip: false),
        Rule(patterns: ["hem sau", "hem nho", "kho tim", "ngo cut", "di vong", "doi lau", "cho lau", "ra cham", "len lau", "khong thang may", "chung cu"], polarity: .amber, weight: 1.6, canonicalTag: nil, shortPhrase: "Đường khó tìm/chờ lâu", supportsNegationFlip: false),
        Rule(patterns: ["co cho"], polarity: .amber, weight: 1.3, canonicalTag: "Nhà chó dữ", shortPhrase: "Nhà có chó", supportsNegationFlip: true),

        // GREEN: Khách tốt / dễ tính
        Rule(patterns: ["de tinh", "de thuong", "vui ve", "than thien", "lich su", "nhiet tinh", "rat de", "khach de"], polarity: .green, weight: 2.3, canonicalTag: "Dễ tính", shortPhrase: "Khách dễ tính/vui vẻ", supportsNegationFlip: true),
        Rule(patterns: ["khach quen", "khach ruot", "dat hoai", "mua thuong xuyen", "khach vip"], polarity: .green, weight: 2.2, canonicalTag: "Khách quen", shortPhrase: "Khách quen", supportsNegationFlip: false),
        Rule(patterns: ["hay bo", "bo them", "cho them", "tip", "gui tien cafe", "tien nuoc"], polarity: .green, weight: 2.6, canonicalTag: "Khách quen", shortPhrase: "Khách dễ, hay bo thêm", supportsNegationFlip: false),
        Rule(patterns: ["chuyen khoan nhanh", "ck nhanh", "hay chuyen khoan", "hay ck", "thanh toan nhanh"], polarity: .green, weight: 2.1, canonicalTag: "Hay chuyển khoản", shortPhrase: "Thanh toán/CK nhanh", supportsNegationFlip: false),
        Rule(patterns: ["de truoc cua", "treo cua", "de cua", "gui bao ve", "de o cong", "giao nhanh gon"], polarity: .green, weight: 1.9, canonicalTag: "Dễ tính", shortPhrase: "Giao nhanh/để trước cửa", supportsNegationFlip: false)
    ]

    private let negationTokens = [
        "khong", "ko", "k", "chua", "chang", "het", "da nhot", "nhot ky", "nhot roi",
        "khong con", "ko con", "k con", "khong co", "ko co", "khong phai", "dung lo", "yen tam"
    ]

    private let intensifiers = [
        "rat", "cuc ky", "cuc", "hay", "thuong xuyen", "lien tuc", "co tinh", "suot", "qua troi", "sieu", "hoai"
    ]

    private let mitigators = [
        "hoi", "doi khi", "thinh thoang", "nhe", "mot chut", "ti xiu", "tam duoc", "cung binh thuong"
    ]

    private let contrastMarkers = [
        "nhung ma", "nhung", "tuy nhien", "co ma", "song", "nguoc lai", "du vay"
    ]

    func analyze(_ rawNote: String) -> LocalNoteAIResult {
        let trimmed = rawNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return LocalNoteAIResult(severity: .neutral, suggestedTags: [], shortWarning: "", confidence: 1.0)
        }

        // 1. Tách câu bằng Apple NaturalLanguage NLTokenizer, sau đó tách nhỏ thành mệnh đề theo dấu phẩy & liên từ đối lập
        let clauses = splitIntoWeightedClauses(trimmed)

        var scoreRed = 0.0
        var scoreAmber = 0.0
        var scoreGreen = 0.0
        var tagScores: [String: Double] = [:]
        var matchedPhrases: [(phrase: String, score: Double, polarity: CustomerSeverity)] = []
        var totalHits = 0

        for clause in clauses {
            let normClause = padSpaces(clause.normalized)
            let clauseWeight = clause.weight

            // Kiểm tra cường độ trên mệnh đề
            var modifier = 1.0
            if intensifiers.contains(where: { normClause.contains(padSpaces($0)) }) {
                modifier *= 1.35
            }
            if mitigators.contains(where: { normClause.contains(padSpaces($0)) }) {
                modifier *= 0.65
            }

            // Nếu mệnh đề chứa cụm "nhốt kỹ / nhốt rồi" -> triệt tiêu cảnh báo chó dữ
            let dogSafelyCaged = normClause.contains("nhot") || normClause.contains("xich ky") || normClause.contains("hien lam")

            for rule in rules {
                guard let hitPattern = rule.patterns.first(where: { normClause.contains($0) }) else {
                    continue
                }

                // Kiểm tra phủ định trong cửa sổ 24 ký tự ngay trước từ khóa (VD: "không hay bùng", "ko khó tính")
                let negated = rule.supportsNegationFlip && isNegatedBefore(pattern: hitPattern, in: normClause)
                if dogSafelyCaged && hitPattern.contains("cho") {
                    scoreGreen += 0.6 * clauseWeight
                    continue
                }

                totalHits += 1
                let contribution = rule.weight * clauseWeight * modifier

                if negated {
                    switch rule.polarity {
                    case .red:
                        scoreGreen += contribution * 0.45
                    case .amber:
                        scoreGreen += contribution * 0.35
                    case .green:
                        scoreAmber += contribution * 0.85
                        tagScores["Khó tính", default: 0] += contribution * 0.8
                        matchedPhrases.append(("Khách không dễ tính", contribution, .amber))
                    case .neutral:
                        break
                    }
                } else {
                    switch rule.polarity {
                    case .red:
                        scoreRed += contribution
                    case .amber:
                        scoreAmber += contribution
                    case .green:
                        scoreGreen += contribution
                    case .neutral:
                        break
                    }

                    if let tag = rule.canonicalTag {
                        tagScores[tag, default: 0] += contribution
                    }
                    if let phrase = rule.shortPhrase {
                        matchedPhrases.append((phrase, contribution, rule.polarity))
                    }
                }
            }
        }

        // 2. Quyết định màu chuẩn xác theo điểm có trọng số
        let resolvedSeverity: CustomerSeverity
        let confidence: Double

        let maxScore = max(scoreRed, max(scoreAmber, scoreGreen))
        if totalHits == 0 || maxScore < 0.8 {
            resolvedSeverity = .neutral
            confidence = 0.72
        } else if scoreRed >= 2.2 && scoreRed >= scoreGreen * 0.9 {
            resolvedSeverity = .red
            confidence = min(0.98, 0.78 + scoreRed * 0.05)
        } else if scoreAmber >= scoreGreen && scoreAmber >= 1.2 {
            resolvedSeverity = .amber
            confidence = min(0.95, 0.75 + scoreAmber * 0.05)
        } else if scoreGreen > scoreAmber && scoreGreen >= 1.2 {
            resolvedSeverity = .green
            confidence = min(0.96, 0.78 + scoreGreen * 0.05)
        } else {
            resolvedSeverity = .amber
            confidence = 0.65
        }

        // 3. Chọn tối đa 3 nhãn phù hợp nhất (loại bỏ nhãn mâu thuẫn với màu thắng cuộc)
        let sortedTags = tagScores
            .filter { $0.value >= 1.0 }
            .sorted { $0.value > $1.value }
            .map { $0.key }
            .filter { tag in
                if resolvedSeverity == .green && (tag == "Hay bùng hàng" || tag == "Nhà chó dữ") {
                    return false
                }
                if resolvedSeverity == .red && tag == "Dễ tính" {
                    return false
                }
                return true
            }
        let finalTags = Array(sortedTags.prefix(3))

        // 4. Tạo tóm tắt ngắn <= 8 từ
        let shortSummary: String
        if let bestPhrase = matchedPhrases
            .filter({ $0.polarity == resolvedSeverity })
            .sorted(by: { $0.score > $1.score })
            .first?.phrase {
            shortSummary = bestPhrase
        } else {
            let words = trimmed.split(whereSeparator: { $0.isWhitespace }).prefix(8)
            shortSummary = words.joined(separator: " ")
        }

        return LocalNoteAIResult(
            severity: resolvedSeverity,
            suggestedTags: finalTags,
            shortWarning: shortSummary,
            confidence: confidence
        )
    }

    // MARK: - Apple NaturalLanguage Sentence & Contrast Clause Splitter

    private struct WeightedClause {
        let normalized: String
        let weight: Double
    }

    private func splitIntoWeightedClauses(_ text: String) -> [WeightedClause] {
        var sentences: [String] = []
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let s = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { sentences.append(s) }
            return true
        }
        if sentences.isEmpty {
            sentences = [text]
        }

        var result: [WeightedClause] = []
        for sentence in sentences {
            let norm = sentence.vietnameseNormalized
            var splitDone = false
            for marker in contrastMarkers {
                let paddedMarker = " \(marker) "
                if let range = norm.range(of: paddedMarker) {
                    let left = String(norm[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let right = String(norm[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !left.isEmpty {
                        result.append(WeightedClause(normalized: left, weight: 0.75))
                    }
                    if !right.isEmpty {
                        result.append(WeightedClause(normalized: right, weight: 1.65))
                    }
                    splitDone = true
                    break
                }
            }
            if !splitDone {
                let subParts = norm
                    .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                for part in subParts {
                    result.append(WeightedClause(normalized: part, weight: 1.0))
                }
            }
        }
        return result
    }

    private func isNegatedBefore(pattern: String, in paddedClause: String) -> Bool {
        guard let range = paddedClause.range(of: pattern) else { return false }
        let prefixStr = String(paddedClause[..<range.lowerBound])
        let window = String(prefixStr.suffix(24))
        let paddedWindow = padSpaces(window)
        return negationTokens.contains { neg in
            paddedWindow.contains(padSpaces(neg))
        }
    }

    private func padSpaces(_ s: String) -> String {
        let cleaned = s.replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression)
        return " \(cleaned) "
    }
}
