import AVFoundation
import Foundation
import Speech
import UIKit

@MainActor
final class MeetingStore: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = MeetingStore()

    @Published var meetings: [MeetingRecord] = []
    @Published var selectedLanguage: SpeechLanguage = .vietnamese
    @Published var liveSttEnabled: Bool = true
    @Published var draftTitle: String = ""

    @Published var isRecording: Bool = false
    @Published var isPaused: Bool = false
    @Published var elapsedSeconds: Double = 0
    @Published var waveform: [CGFloat] = Array(repeating: 0.08, count: 32)
    @Published var liveSegments: [TranscriptSegment] = []
    @Published var livePartialText: String = ""
    @Published var liveBookmarks: [MeetingBookmark] = []
    @Published var sttNotice: String? = nil

    @Published var isTranscribingFile: Bool = false
    @Published var toastMessage: String? = nil

    // Audio playback state
    @Published var activePlaybackMeetingId: String? = nil
    @Published var isPlayingAudio: Bool = false
    @Published var playbackPositionSec: Double = 0
    @Published var playbackDurationSec: Double = 1
    @Published var playbackSpeed: Float = 1.0

    private var audioEngine: AVAudioEngine?
    private var recordingFile: AVAudioFile?
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var currentRecognitionStartSec: Double = 0
    private var lastSttRestartAt: Date = Date()
    private var currentLiveChunkText: String = ""

    private var activeMeetingId: String = ""
    private var activeFileName: String = ""
    private var accumulatedSec: Double = 0
    private var segmentStartDate: Date = Date()
    private var recordTimer: Timer?

    private var audioPlayer: AVAudioPlayer?
    private var playbackTimer: Timer?

    var recordingsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("MeetNoteRecordings", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private var indexFileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("meetnote_index.json")
    }

    private override init() {
        super.init()
        loadMeetings()
    }

    func audioURL(for meeting: MeetingRecord) -> URL? {
        guard !meeting.audioFileName.isEmpty else { return nil }
        let url = recordingsDirectory.appendingPathComponent(meeting.audioFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: - Recording + Simultaneous Live Speech Recognition (AVAudioEngine)

    func requestPermissionsAndStartRecording() {
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] micGranted in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard micGranted else {
                    self.showToast("Vui lòng cấp quyền Micro trong Cài đặt iPhone để ghi âm")
                    return
                }
                if self.liveSttEnabled {
                    SFSpeechRecognizer.requestAuthorization { status in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            if status != .authorized {
                                self.sttNotice = "Chưa cấp quyền Nhận diện giọng nói — vẫn ghi âm bình thường."
                            }
                            self.beginRecordingSession(allowStt: status == .authorized && self.liveSttEnabled)
                        }
                    }
                } else {
                    self.beginRecordingSession(allowStt: false)
                }
            }
        }
    }

    private func beginRecordingSession(allowStt: Bool) {
        stopAudioPlayback()
        cleanupRecordingEngine()

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
        } catch {
            showToast("Không khởi tạo được phiên âm thanh: \(error.localizedDescription)")
            return
        }

        let meetingId = UUID().uuidString
        let fileName = "meeting_\(meetingId).m4a"
        let fileURL = recordingsDirectory.appendingPathComponent(fileName)

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        let outputSettings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: inputFormat.sampleRate,
            AVNumberOfChannelsKey: inputFormat.channelCount,
            AVEncoderBitRateKey: 96_000
        ]

        do {
            let file = try AVAudioFile(forWriting: fileURL, settings: outputSettings, commonFormat: inputFormat.commonFormat, interleaved: inputFormat.isInterleaved)
            self.recordingFile = file
            self.audioEngine = engine
            self.activeMeetingId = meetingId
            self.activeFileName = fileName

            self.liveSegments = []
            self.livePartialText = ""
            self.liveBookmarks = []
            self.currentLiveChunkText = ""
            self.waveform = Array(repeating: 0.08, count: 32)
            self.accumulatedSec = 0
            self.elapsedSeconds = 0
            self.segmentStartDate = Date()
            self.isPaused = false
            self.sttNotice = nil

            inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
                guard let self else { return }
                let pausedNow = self.isPaused
                if !pausedNow {
                    try? self.recordingFile?.write(from: buffer)
                    self.recognitionRequest?.append(buffer)
                    let level = Self.computeNormalizedPower(from: buffer)
                    DispatchQueue.main.async {
                        if !self.isPaused && self.isRecording {
                            self.waveform.removeFirst()
                            self.waveform.append(level)
                        }
                    }
                }
            }

            engine.prepare()
            try engine.start()

            self.isRecording = true
            if allowStt {
                startSpeechRecognitionCycle()
            }
            startRecordTimer()
        } catch {
            cleanupRecordingEngine()
            showToast("Không thể bắt đầu ghi âm: \(error.localizedDescription)")
        }
    }

    func togglePauseRecording() {
        guard isRecording else { return }
        if isPaused {
            segmentStartDate = Date()
            isPaused = false
            if liveSttEnabled && SFSpeechRecognizer.authorizationStatus() == .authorized {
                startSpeechRecognitionCycle()
            }
        } else {
            accumulatedSec += Date().timeIntervalSince(segmentStartDate)
            elapsedSeconds = accumulatedSec
            isPaused = true
            flushCurrentSpeechChunkAndStopTask()
        }
    }

    func addLiveBookmark(note: String) {
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalNote = clean.isEmpty ? "Điểm quan trọng cần xem lại" : clean
        liveBookmarks.append(MeetingBookmark(timestampSeconds: elapsedSeconds, note: finalNote))
        showToast("Đã đánh dấu mốc: \(finalNote)")
    }

    func stopAndSummarize() -> MeetingRecord {
        let finalDuration = isPaused ? accumulatedSec : accumulatedSec + Date().timeIntervalSince(segmentStartDate)
        flushCurrentSpeechChunkAndStopTask()
        cleanupRecordingEngine()

        isRecording = false
        isPaused = false
        elapsedSeconds = 0

        let fullText = liveSegments.map { $0.text }.joined(separator: "\n")
        let summary = LocalMeetingSummarizer.summarize(transcript: fullText, bookmarks: liveBookmarks)

        let fmt = DateFormatter()
        fmt.dateFormat = "'Cuộc họp' dd/MM • HH:mm"
        let title = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? fmt.string(from: Date())
            : draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        let record = MeetingRecord(
            id: activeMeetingId.isEmpty ? UUID().uuidString : activeMeetingId,
            title: title,
            createdAt: Date(),
            durationSeconds: max(0, finalDuration),
            audioFileName: activeFileName,
            languageCode: selectedLanguage.rawValue,
            segments: liveSegments,
            fullTranscript: fullText,
            bookmarks: liveBookmarks,
            summary: summary
        )

        draftTitle = ""
        liveSegments = []
        livePartialText = ""
        liveBookmarks = []
        sttNotice = nil

        meetings.insert(record, at: 0)
        persistMeetings()
        showToast("Đã lưu & tóm tắt biên bản cuộc họp!")
        return record
    }

    private func startSpeechRecognitionCycle() {
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: selectedLanguage.rawValue)),
              recognizer.isAvailable else {
            sttNotice = "Nhận diện giọng nói tạm thời không khả dụng — vẫn ghi âm bình thường."
            return
        }

        speechRecognizer = recognizer
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }
        recognitionRequest = request
        currentRecognitionStartSec = elapsedSeconds
        currentLiveChunkText = ""
        lastSttRestartAt = Date()
        sttNotice = "Đang chuyển lời trực tiếp (\(selectedLanguage.label))..."

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording, !self.isPaused else { return }
                if let result {
                    let txt = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !txt.isEmpty {
                        self.currentLiveChunkText = txt
                        self.livePartialText = txt
                    }
                    if result.isFinal {
                        self.commitCurrentChunkIfNeeded()
                        self.startSpeechRecognitionCycle()
                    }
                } else if error != nil {
                    self.commitCurrentChunkIfNeeded()
                    // Tự khởi động lại sau 0.6s nếu Apple kết thúc phiên nhận diện tạm thời
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                        guard let self, self.isRecording, !self.isPaused, self.liveSttEnabled else { return }
                        self.startSpeechRecognitionCycle()
                    }
                }
            }
        }
    }

    private func commitCurrentChunkIfNeeded() {
        let trimmed = currentLiveChunkText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            liveSegments.append(TranscriptSegment(timestampSeconds: currentRecognitionStartSec, text: trimmed))
        }
        currentLiveChunkText = ""
        livePartialText = ""
    }

    private func flushCurrentSpeechChunkAndStopTask() {
        commitCurrentChunkIfNeeded()
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
    }

    private func startRecordTimer() {
        recordTimer?.invalidate()
        recordTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording, !self.isPaused else { return }
                self.elapsedSeconds = self.accumulatedSec + Date().timeIntervalSince(self.segmentStartDate)
                // Apple giới hạn 60 giây/phiên SFSpeechRecognizer -> tự xoay phiên mỗi 50 giây để ghi lời liên tục nhiều giờ
                if self.liveSttEnabled && self.recognitionTask != nil && Date().timeIntervalSince(self.lastSttRestartAt) >= 50 {
                    self.commitCurrentChunkIfNeeded()
                    self.startSpeechRecognitionCycle()
                }
            }
        }
    }

    private func cleanupRecordingEngine() {
        recordTimer?.invalidate()
        recordTimer = nil
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        recordingFile = nil
    }

    private nonisolated static func computeNormalizedPower(from buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let channelData = buffer.floatChannelData?[0] else { return 0.08 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0.08 }
        var sum: Float = 0
        for i in stride(from: 0, to: frameLength, by: 4) {
            let s = channelData[i]
            sum += s * s
        }
        let rms = sqrt(sum / Float(max(1, frameLength / 4)))
        let scaled = CGFloat(min(1.0, max(0.06, rms * 7.5)))
        return scaled
    }

    // MARK: - Re-transcribe Recorded File On-Device (iOS SFSpeechURLRecognitionRequest)

    func transcribeRecordedAudio(meetingId: String) {
        guard let idx = meetings.firstIndex(where: { $0.id == meetingId }),
              let fileURL = audioURL(for: meetings[idx]) else {
            showToast("Không tìm thấy tệp ghi âm để chuyển lời")
            return
        }

        let lang = meetings[idx].languageCode
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard status == .authorized else {
                    self.showToast("Vui lòng cấp quyền Nhận diện giọng nói trong Cài đặt iPhone")
                    return
                }
                guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: lang)), recognizer.isAvailable else {
                    self.showToast("Bộ nhận diện giọng nói của máy tạm không khả dụng")
                    return
                }

                self.isTranscribingFile = true
                let req = SFSpeechURLRecognitionRequest(url: fileURL)
                if #available(iOS 16.0, *) { req.addsPunctuation = true }

                recognizer.recognitionTask(with: req) { [weak self] result, error in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if let result, result.isFinal {
                            let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                            self.isTranscribingFile = false
                            if !text.isEmpty {
                                self.updateMeeting(meetingId: meetingId, title: self.meetings[idx].title, transcript: text)
                                self.showToast("Đã chuyển lời & tóm tắt lại thành công!")
                            }
                        } else if let error {
                            self.isTranscribingFile = false
                            self.showToast("Lỗi chuyển lời: \(error.localizedDescription)")
                        }
                    }
                }
            }
        }
    }

    // MARK: - CRUD & Demo

    func updateMeeting(meetingId: String, title: String, transcript: String) {
        guard let idx = meetings.firstIndex(where: { $0.id == meetingId }) else { return }
        let old = meetings[idx]
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let newSummary = LocalMeetingSummarizer.summarize(
            transcript: cleanTranscript,
            bookmarks: old.bookmarks,
            existingActionItems: old.summary.actionItems
        )
        meetings[idx].title = cleanTitle.isEmpty ? old.title : cleanTitle
        meetings[idx].fullTranscript = cleanTranscript
        meetings[idx].summary = newSummary
        persistMeetings()
    }

    func toggleActionItem(meetingId: String, actionId: String) {
        guard let mIdx = meetings.firstIndex(where: { $0.id == meetingId }),
              let aIdx = meetings[mIdx].summary.actionItems.firstIndex(where: { $0.id == actionId }) else { return }
        meetings[mIdx].summary.actionItems[aIdx].isDone.toggle()
        persistMeetings()
    }

    func deleteMeeting(_ meeting: MeetingRecord) {
        if activePlaybackMeetingId == meeting.id { stopAudioPlayback() }
        if let url = audioURL(for: meeting) {
            try? FileManager.default.removeItem(at: url)
        }
        meetings.removeAll { $0.id == meeting.id }
        persistMeetings()
        showToast("Đã xóa: \(meeting.title)")
    }

    func createSampleDemoMeeting() -> MeetingRecord {
        let sampleText = """
        Chào mọi người, hôm nay nhóm họp chốt kế hoạch ra mắt phiên bản ứng dụng tháng 12.
        Về tiến độ kỹ thuật, đội Android và iOS đã hoàn thành 90% giao diện và tính năng ghi âm nền.
        Tuy nhiên vẫn còn một vấn đề chậm khi đồng bộ tệp dung lượng lớn trên mạng 4G yếu, cần lưu ý kiểm tra kỹ.
        Nhóm thống nhất chọn phương án tối ưu nén âm thanh AAC 96kbps để giảm 50% dung lượng lưu trữ.
        Mọi người đồng ý chốt ngày phát hành chính thức là thứ Sáu tuần này lúc 18h00.
        Anh Minh phụ trách kiểm tra lại toàn bộ quy trình kiểm thử và gửi báo cáo lỗi trước ngày thứ Năm.
        Chị Lan cần chuẩn bị tài liệu hướng dẫn người dùng và cập nhật ảnh giới thiệu trên kho ứng dụng trước 15h ngày mai.
        Đội Backend sẽ triển khai bản vá tốc độ tải và xác nhận kết quả trước deadline thứ Tư.
        """
        let sentences = LocalMeetingSummarizer.splitIntoSentences(sampleText)
        let segs = sentences.enumerated().map { i, txt in
            TranscriptSegment(timestampSeconds: Double(i * 24), text: txt)
        }
        let bms = [
            MeetingBookmark(timestampSeconds: 72, note: "Chốt nén AAC 96kbps giảm 50% dung lượng"),
            MeetingBookmark(timestampSeconds: 96, note: "Chốt ngày phát hành thứ Sáu 18h00")
        ]
        let summary = LocalMeetingSummarizer.summarize(transcript: sampleText, bookmarks: bms)
        let demo = MeetingRecord(
            title: "Họp chốt kế hoạch ra mắt App (Mẫu)",
            createdAt: Date(),
            durationSeconds: 195,
            audioFileName: "",
            segments: segs,
            fullTranscript: sampleText,
            bookmarks: bms,
            summary: summary
        )
        meetings.insert(demo, at: 0)
        persistMeetings()
        showToast("Đã tạo biên bản mẫu để xem thử tóm tắt!")
        return demo
    }

    // MARK: - Audio Playback (AVAudioPlayer)

    func togglePlayback(for meeting: MeetingRecord) {
        if activePlaybackMeetingId == meeting.id, let player = audioPlayer {
            if player.isPlaying {
                player.pause()
                isPlayingAudio = false
                playbackTimer?.invalidate()
            } else {
                player.play()
                isPlayingAudio = true
                startPlaybackTimer()
            }
            return
        }
        playMeeting(meeting, atSeconds: 0)
    }

    func playMeeting(_ meeting: MeetingRecord, atSeconds: Double) {
        guard let url = audioURL(for: meeting) else {
            showToast("Biên bản này không có tệp ghi âm đính kèm")
            return
        }
        if activePlaybackMeetingId == meeting.id, let player = audioPlayer {
            player.currentTime = max(0, min(atSeconds, player.duration))
            playbackPositionSec = player.currentTime
            if !player.isPlaying {
                player.play()
                isPlayingAudio = true
                startPlaybackTimer()
            }
            return
        }

        stopAudioPlayback()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.enableRate = true
            player.rate = playbackSpeed
            player.currentTime = max(0, min(atSeconds, player.duration))
            player.play()

            audioPlayer = player
            activePlaybackMeetingId = meeting.id
            playbackDurationSec = max(1, player.duration)
            playbackPositionSec = player.currentTime
            isPlayingAudio = true
            startPlaybackTimer()
        } catch {
            showToast("Không thể phát tệp ghi âm: \(error.localizedDescription)")
        }
    }

    func seekAudio(to seconds: Double) {
        guard let player = audioPlayer else { return }
        let clamped = max(0, min(seconds, player.duration))
        player.currentTime = clamped
        playbackPositionSec = clamped
    }

    func seekAudio(by delta: Double) {
        guard let player = audioPlayer else { return }
        seekAudio(to: player.currentTime + delta)
    }

    func cyclePlaybackSpeed() {
        let speeds: [Float] = [1.0, 1.25, 1.5, 2.0]
        if let idx = speeds.firstIndex(of: playbackSpeed) {
            playbackSpeed = speeds[(idx + 1) % speeds.count]
        } else {
            playbackSpeed = 1.0
        }
        audioPlayer?.rate = playbackSpeed
    }

    func stopAudioPlayback() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        audioPlayer?.stop()
        audioPlayer = nil
        activePlaybackMeetingId = nil
        isPlayingAudio = false
        playbackPositionSec = 0
    }

    private func startPlaybackTimer() {
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.audioPlayer, player.isPlaying else { return }
                self.playbackPositionSec = player.currentTime
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlayingAudio = false
            self.playbackPositionSec = 0
            self.playbackTimer?.invalidate()
        }
    }

    // MARK: - Persistence & Toast

    private func loadMeetings() {
        guard let data = try? Data(contentsOf: indexFileURL),
              let decoded = try? JSONDecoder().decode([MeetingRecord].self, from: data) else {
            meetings = []
            return
        }
        meetings = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    private func persistMeetings() {
        if let data = try? JSONEncoder().encode(meetings) {
            try? data.write(to: indexFileURL, options: .atomic)
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self?.toastMessage == message {
                self?.toastMessage = nil
            }
        }
    }
}
