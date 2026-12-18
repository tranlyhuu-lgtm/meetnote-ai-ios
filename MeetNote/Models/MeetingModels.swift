import Foundation

enum SpeechLanguage: String, CaseIterable, Codable {
    case vietnamese = "vi-VN"
    case english = "en-US"

    var label: String {
        switch self {
        case .vietnamese: return "Tiếng Việt"
        case .english: return "English"
        }
    }
}

struct TranscriptSegment: Identifiable, Codable, Equatable {
    let id: String
    let timestampSeconds: Double
    let text: String

    init(id: String = UUID().uuidString, timestampSeconds: Double, text: String) {
        self.id = id
        self.timestampSeconds = timestampSeconds
        self.text = text
    }
}

struct MeetingBookmark: Identifiable, Codable, Equatable {
    let id: String
    let timestampSeconds: Double
    let note: String

    init(id: String = UUID().uuidString, timestampSeconds: Double, note: String) {
        self.id = id
        self.timestampSeconds = timestampSeconds
        self.note = note
    }
}

struct ActionItem: Identifiable, Codable, Equatable {
    let id: String
    let text: String
    var isDone: Bool

    init(id: String = UUID().uuidString, text: String, isDone: Bool = false) {
        self.id = id
        self.text = text
        self.isDone = isDone
    }
}

struct MeetingSummary: Codable, Equatable {
    var overview: String = ""
    var keyPoints: [String] = []
    var decisions: [String] = []
    var actionItems: [ActionItem] = []
    var risks: [String] = []
    var keywords: [String] = []
}

struct MeetingRecord: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    let createdAt: Date
    var durationSeconds: Double
    var audioFileName: String
    var languageCode: String
    var segments: [TranscriptSegment]
    var fullTranscript: String
    var bookmarks: [MeetingBookmark]
    var summary: MeetingSummary

    init(
        id: String = UUID().uuidString,
        title: String,
        createdAt: Date = Date(),
        durationSeconds: Double = 0,
        audioFileName: String = "",
        languageCode: String = SpeechLanguage.vietnamese.rawValue,
        segments: [TranscriptSegment] = [],
        fullTranscript: String = "",
        bookmarks: [MeetingBookmark] = [],
        summary: MeetingSummary = MeetingSummary()
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.durationSeconds = durationSeconds
        self.audioFileName = audioFileName
        self.languageCode = languageCode
        self.segments = segments
        self.fullTranscript = fullTranscript
        self.bookmarks = bookmarks
        self.summary = summary
    }
}

enum TimeFormatters {
    static func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func formatDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "dd/MM/yyyy • HH:mm"
        return fmt.string(from: date)
    }
}
