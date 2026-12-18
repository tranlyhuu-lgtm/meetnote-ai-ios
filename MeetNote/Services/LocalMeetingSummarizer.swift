import Foundation

/// Bộ tóm tắt ý chính cuộc họp chạy 100% cục bộ trên iPhone (KHÔNG cần API key / KHÔNG cần Internet):
/// TF-IDF + vị trí câu + từ khóa tín hiệu cuộc họp (quyết định, đầu việc, rủi ro, số liệu) + khử trùng lặp Jaccard.
enum LocalMeetingSummarizer {

    private static let stopwords: Set<String> = [
        "và", "là", "của", "có", "cho", "với", "trong", "này", "đó", "được", "các", "những",
        "một", "hai", "ba", "nhưng", "mà", "thì", "lại", "đã", "đang", "sẽ", "cũng", "rất",
        "nhiều", "ít", "khi", "nếu", "vì", "do", "nên", "như", "về", "từ", "đến", "tại", "ở",
        "ra", "vào", "lên", "xuống", "qua", "theo", "để", "nữa", "rồi", "vậy", "thế", "nào",
        "gì", "ai", "đâu", "sao", "không", "chưa", "chỉ", "mới", "vẫn", "hơn", "nhất", "cùng",
        "hay", "hoặc", "bị", "bởi", "còn", "tôi", "mình", "bạn", "chúng", "ta", "anh", "chị",
        "em", "mọi", "người", "cái", "việc", "nha", "nhé", "ạ", "ờ", "à", "ừ", "ừm", "kiểu",
        "nói", "chung", "hôm", "nay", "bây", "giờ", "lúc", "sau", "trước", "đây", "kia",
        "the", "and", "for", "that", "this", "with", "from", "have", "has", "had", "are", "was",
        "were", "will", "would", "could", "should", "about", "into", "over", "after", "before",
        "been", "being", "their", "there", "they", "them", "then", "than", "also", "just", "very",
        "more", "most", "some", "such", "only", "other", "your", "our", "you", "can", "not", "but"
    ]

    private static let decisionCues: [String] = [
        "chốt", "thống nhất", "quyết định", "đồng ý", "phê duyệt", "duyệt", "xác nhận",
        "kết luận", "áp dụng", "chọn phương án", "thông qua", "cam kết", "nhất trí",
        "agreed", "decided", "approved", "confirmed", "finalized", "concluded"
    ]

    private static let actionCues: [String] = [
        "cần làm", "cần phải", "phụ trách", "giao cho", "hoàn thành", "gửi lại", "gửi báo cáo",
        "kiểm tra", "triển khai", "chuẩn bị", "báo cáo", "deadline", "hạn chót", "trước ngày",
        "tuần sau", "ngày mai", "thứ hai", "thứ ba", "thứ tư", "thứ năm", "thứ sáu",
        "sẽ làm", "phải xong", "nhớ", "bổ sung", "cập nhật", "liên hệ", "xử lý", "chỉnh sửa",
        "todo", "action item", "follow up", "assign", "deliver", "by friday", "tomorrow", "next week"
    ]

    private static let riskCues: [String] = [
        "vấn đề", "lỗi", "chậm", "trễ", "rủi ro", "khó khăn", "vướng mắc", "chưa xong",
        "thiếu", "cần lưu ý", "lưu ý", "cảnh báo", "nghẽn", "tồn đọng", "phát sinh",
        "issue", "blocker", "risk", "delay", "problem", "concern", "warning"
    ]

    private struct ScoredSentence {
        let index: Int
        let sentence: String
        let wordSet: Set<String>
        let score: Double
    }

    static func summarize(
        transcript: String,
        bookmarks: [MeetingBookmark] = [],
        existingActionItems: [ActionItem] = []
    ) -> MeetingSummary {
        let cleanText = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let bookmarkNotes = bookmarks
            .map { "[\(TimeFormatters.formatDuration($0.timestampSeconds))] \($0.note.trimmingCharacters(in: .whitespacesAndNewlines))" }
            .filter { !$0.isEmpty }

        if cleanText.isEmpty {
            let overview = bookmarkNotes.isEmpty
                ? "Chưa có văn bản chuyển lời để tóm tắt. Bạn có thể bấm \"Chuyển lời từ file ghi âm\" hoặc nhập nội dung rồi tóm tắt ngay."
                : "Cuộc họp có \(bookmarkNotes.count) mốc đánh dấu quan trọng."
            return MeetingSummary(overview: overview, keyPoints: bookmarkNotes)
        }

        let sentences = splitIntoSentences(cleanText)
        if sentences.isEmpty {
            return MeetingSummary(overview: String(cleanText.prefix(240)), keyPoints: [cleanText])
        }

        let tokenized = sentences.map { tokenize($0) }
        var docFreq: [String: Int] = [:]
        var totalFreq: [String: Int] = [:]

        for words in tokenized {
            for w in words { totalFreq[w, default: 0] += 1 }
            for w in Set(words) { docFreq[w, default: 0] += 1 }
        }

        let n = Double(max(1, sentences.count))
        let scored: [ScoredSentence] = sentences.enumerated().map { idx, sentence in
            let words = tokenized[idx]
            let lower = sentence.lowercased()
            let tfidf: Double
            if words.isEmpty {
                tfidf = 0
            } else {
                let sum = words.reduce(0.0) { acc, w in
                    let tf = Double(totalFreq[w] ?? 1)
                    let df = Double(docFreq[w] ?? 1)
                    let idf = log((n + 1.0) / (df + 1.0)) + 1.0
                    return acc + tf * idf
                }
                tfidf = sum / Double(words.count + 2)
            }

            var bonus = 0.0
            if idx == 0 || idx == sentences.count - 1 { bonus += 0.6 }
            if decisionCues.contains(where: { lower.contains($0) }) { bonus += 2.2 }
            if actionCues.contains(where: { lower.contains($0) }) { bonus += 1.9 }
            if riskCues.contains(where: { lower.contains($0) }) { bonus += 1.5 }
            if sentence.range(of: "\\b\\d+", options: .regularExpression) != nil { bonus += 0.8 }
            if words.count < 3 { bonus -= 1.2 }

            return ScoredSentence(index: idx, sentence: sentence, wordSet: Set(words), score: tfidf + bonus)
        }

        let keywords = totalFreq
            .filter { $0.key.count >= 2 }
            .sorted { a, b in
                if a.value != b.value { return a.value > b.value }
                return a.key.count > b.key.count
            }
            .prefix(6)
            .map { $0.key }

        let targetPoints: Int
        switch sentences.count {
        case ...3: targetPoints = sentences.count
        case ...8: targetPoints = 4
        case ...16: targetPoints = 5
        default: targetPoints = 6
        }

        let selectedKeyPoints = selectDiverseTop(scored, limit: targetPoints)
            .sorted { $0.index < $1.index }
            .map { $0.sentence }

        let overview = selectDiverseTop(scored, limit: min(2, sentences.count))
            .sorted { $0.index < $1.index }
            .map { $0.sentence }
            .joined(separator: " ")

        let decisionCandidates = scored.filter { s in
            let l = s.sentence.lowercased()
            return decisionCues.contains(where: { l.contains($0) })
        }
        let decisions = selectDiverseTop(decisionCandidates, limit: 5)
            .sorted { $0.index < $1.index }
            .map { $0.sentence }

        let oldDone = Dictionary(uniqueKeysWithValues: existingActionItems.map { ($0.text, $0.isDone) })
        let actionCandidates = scored.filter { s in
            let l = s.sentence.lowercased()
            return actionCues.contains(where: { l.contains($0) })
        }
        let actions = selectDiverseTop(actionCandidates, limit: 6)
            .sorted { $0.index < $1.index }
            .map { ActionItem(text: $0.sentence, isDone: oldDone[$0.sentence] ?? false) }

        let riskCandidates = scored.filter { s in
            let l = s.sentence.lowercased()
            return riskCues.contains(where: { l.contains($0) })
        }
        let risks = selectDiverseTop(riskCandidates, limit: 4)
            .sorted { $0.index < $1.index }
            .map { $0.sentence }

        var mergedPoints: [String] = []
        for p in (bookmarkNotes + selectedKeyPoints) where !mergedPoints.contains(p) {
            mergedPoints.append(p)
        }

        return MeetingSummary(
            overview: overview,
            keyPoints: Array(mergedPoints.prefix(8)),
            decisions: decisions,
            actionItems: actions,
            risks: risks,
            keywords: Array(keywords)
        )
    }

    static func splitIntoSentences(_ text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let pattern = "(?<=[.!?])\\s+|\\n+"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [normalized]
        }
        let ns = normalized as NSString
        let matches = regex.matches(in: normalized, range: NSRange(location: 0, length: ns.length))
        var parts: [String] = []
        var lastEnd = 0
        for m in matches {
            let range = NSRange(location: lastEnd, length: m.range.location - lastEnd)
            let chunk = ns.substring(with: range)
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-*•")))
            if chunk.count >= 6 { parts.append(chunk) }
            lastEnd = m.range.location + m.range.length
        }
        if lastEnd < ns.length {
            let tail = ns.substring(from: lastEnd)
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-*•")))
            if tail.count >= 6 { parts.append(tail) }
        }

        if parts.count == 1 {
            let single = parts[0]
            let words = single.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
            if words.count > 28 {
                let byComma = single.components(separatedBy: CharacterSet(charactersIn: ",;"))
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { $0.count >= 10 }
                if byComma.count >= 3 { return byComma }
                var chunked: [String] = []
                var idx = 0
                while idx < words.count {
                    let end = min(idx + 18, words.count)
                    chunked.append(words[idx..<end].joined(separator: " "))
                    idx = end
                }
                return chunked
            }
        }
        return parts
    }

    private static func tokenize(_ sentence: String) -> [String] {
        let lower = sentence.lowercased()
        let allowed = CharacterSet.alphanumerics.union(.whitespaces)
        let cleaned = String(lower.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })
        return cleaned
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { $0.count >= 2 && !stopwords.contains($0) }
    }

    private static func selectDiverseTop(_ candidates: [ScoredSentence], limit: Int) -> [ScoredSentence] {
        let sorted = candidates.sorted { $0.score > $1.score }
        var chosen: [ScoredSentence] = []
        for cand in sorted {
            if chosen.count >= limit { break }
            let redundant = chosen.contains { jaccard($0.wordSet, cand.wordSet) > 0.55 }
            if !redundant { chosen.append(cand) }
        }
        return chosen
    }

    private static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let inter = Double(a.intersection(b).count)
        let union = Double(max(1, a.count + b.count - Int(inter)))
        return inter / union
    }

    static func exportMarkdown(_ meeting: MeetingRecord) -> String {
        var lines: [String] = []
        lines.append("# Biên bản cuộc họp: \(meeting.title)")
        lines.append("- **Thời gian:** \(TimeFormatters.formatDate(meeting.createdAt))")
        lines.append("- **Thời lượng:** \(TimeFormatters.formatDuration(meeting.durationSeconds))")
        if !meeting.summary.keywords.isEmpty {
            lines.append("- **Từ khóa:** \(meeting.summary.keywords.joined(separator: ", "))")
        }
        lines.append("")

        if !meeting.summary.overview.isEmpty {
            lines.append("## 1. Tóm tắt tổng quan")
            lines.append(meeting.summary.overview)
            lines.append("")
        }
        if !meeting.summary.keyPoints.isEmpty {
            lines.append("## 2. Ý chính cuộc họp")
            meeting.summary.keyPoints.forEach { lines.append("- \($0)") }
            lines.append("")
        }
        if !meeting.summary.decisions.isEmpty {
            lines.append("## 3. Quyết định đã chốt")
            meeting.summary.decisions.forEach { lines.append("- \($0)") }
            lines.append("")
        }
        if !meeting.summary.actionItems.isEmpty {
            lines.append("## 4. Đầu việc cần làm (Action Items)")
            meeting.summary.actionItems.forEach { item in
                lines.append("- [\(item.isDone ? "x" : " ")] \(item.text)")
            }
            lines.append("")
        }
        if !meeting.summary.risks.isEmpty {
            lines.append("## 5. Lưu ý & Rủi ro")
            meeting.summary.risks.forEach { lines.append("- \($0)") }
            lines.append("")
        }
        if !meeting.bookmarks.isEmpty {
            lines.append("## Mốc thời gian đánh dấu")
            meeting.bookmarks.forEach { bm in
                lines.append("- [\(TimeFormatters.formatDuration(bm.timestampSeconds))] \(bm.note)")
            }
            lines.append("")
        }
        if !meeting.fullTranscript.isEmpty {
            lines.append("## Nội dung chi tiết (Transcript)")
            if !meeting.segments.isEmpty {
                meeting.segments.forEach { seg in
                    lines.append("- `[\(TimeFormatters.formatDuration(seg.timestampSeconds))]` \(seg.text)")
                }
            } else {
                lines.append(meeting.fullTranscript)
            }
        }
        return lines.joined(separator: "\n")
    }
}
