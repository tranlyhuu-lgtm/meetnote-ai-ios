import SwiftUI
import UIKit

struct MeetingDetailView: View {
    @ObservedObject var store: MeetingStore
    let meetingId: String

    @State private var selectedSubTab: Int = 0
    @State private var editableTitle: String = ""
    @State private var editableTranscript: String = ""

    private let indigo = Color(red: 0.39, green: 0.40, blue: 0.95)
    private let cyan = Color(red: 0.02, green: 0.71, blue: 0.83)
    private let emerald = Color(red: 0.06, green: 0.73, blue: 0.51)
    private let amber = Color(red: 0.96, green: 0.62, blue: 0.04)
    private let rose = Color(red: 0.96, green: 0.25, blue: 0.37)
    private let bg = Color(red: 0.04, green: 0.06, blue: 0.10)
    private let cardBg = Color(red: 0.09, green: 0.12, blue: 0.20)

    private var meeting: MeetingRecord? {
        store.meetings.first { $0.id == meetingId }
    }

    var body: some View {
        Group {
            if let m = meeting {
                detailBody(m)
                    .onAppear {
                        editableTitle = m.title
                        editableTranscript = m.fullTranscript
                    }
                    .onChange(of: m.fullTranscript) { newVal in
                        editableTranscript = newVal
                    }
            } else {
                Text("Biên bản không tồn tại")
                    .foregroundStyle(.secondary)
            }
        }
        .background(bg.ignoresSafeArea())
        .onDisappear {
            store.stopAudioPlayback()
        }
    }

    private func detailBody(_ m: MeetingRecord) -> some View {
        let audioFileURL = store.audioURL(for: m)
        let isThisPlaying = store.activePlaybackMeetingId == m.id && store.isPlayingAudio
        let currentPos = store.activePlaybackMeetingId == m.id ? store.playbackPositionSec : 0
        let totalDur = max(1, (store.activePlaybackMeetingId == m.id ? store.playbackDurationSec : m.durationSeconds))
        let markdown = LocalMeetingSummarizer.exportMarkdown(m)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Header info
                VStack(alignment: .leading, spacing: 4) {
                    Text(m.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    Text("\(TimeFormatters.formatDate(m.createdAt))  •  \(TimeFormatters.formatDuration(m.durationSeconds))")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }

                // Audio Player Card (when audio exists)
                if let url = audioFileURL {
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            Button {
                                store.togglePlayback(for: m)
                            } label: {
                                Image(systemName: isThisPlaying ? "pause.fill" : "play.fill")
                                    .font(.title3)
                                    .foregroundStyle(.white)
                                    .frame(width: 42, height: 42)
                                    .background(LinearGradient(colors: [indigo, cyan], startPoint: .leading, endPoint: .trailing))
                                    .clipShape(Circle())
                            }

                            Button {
                                store.seekAudio(by: -10)
                            } label: {
                                Image(systemName: "gobackward.10")
                                    .font(.title3)
                                    .foregroundStyle(.white)
                            }

                            Button {
                                store.seekAudio(by: 10)
                            } label: {
                                Image(systemName: "goforward.10")
                                    .font(.title3)
                                    .foregroundStyle(.white)
                            }

                            Spacer()

                            Text("\(TimeFormatters.formatDuration(currentPos)) / \(TimeFormatters.formatDuration(totalDur))")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.white.opacity(0.75))

                            Button {
                                store.cyclePlaybackSpeed()
                            } label: {
                                Text(String(format: "%.2gx", store.playbackSpeed))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(cyan)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.10))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }

                        Slider(
                            value: Binding(
                                get: { min(currentPos, totalDur) },
                                set: { store.seekAudio(to: $0) }
                            ),
                            in: 0...totalDur
                        )
                        .tint(cyan)

                        HStack(spacing: 10) {
                            Button {
                                store.transcribeRecordedAudio(meetingId: m.id)
                            } label: {
                                HStack(spacing: 5) {
                                    if store.isTranscribingFile {
                                        ProgressView().tint(.white).scaleEffect(0.75)
                                    } else {
                                        Image(systemName: "waveform.badge.magnifyingglass")
                                    }
                                    Text(store.isTranscribingFile ? "Đang chuyển lời..." : "Chuyển lời từ file ghi âm")
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(indigo.opacity(0.28))
                                .clipShape(Capsule())
                            }
                            .disabled(store.isTranscribingFile)

                            Spacer()

                            ShareLink(item: url) {
                                Label("Chia sẻ .m4a", systemImage: "square.and.arrow.up")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(emerald)
                            }
                        }
                    }
                    .padding(14)
                    .background(cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                // Sub-tabs
                Picker("", selection: $selectedSubTab) {
                    Text("Tóm tắt ý chính").tag(0)
                    Text("Nội dung & Sửa").tag(1)
                }
                .pickerStyle(.segmented)

                if selectedSubTab == 0 {
                    // 1. Overview & Keywords
                    sectionCard(title: "Tóm tắt tổng quan", color: cyan) {
                        Text(m.summary.overview.isEmpty ? "Chưa có dữ liệu văn bản để tóm tắt." : m.summary.overview)
                            .font(.subheadline)
                            .foregroundStyle(.white)

                        if !m.summary.keywords.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(m.summary.keywords, id: \.self) { kw in
                                        Text("#\(kw)")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(cyan)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(indigo.opacity(0.25))
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }

                    // 2. Key Points
                    if !m.summary.keyPoints.isEmpty {
                        sectionCard(title: "Ý chính cuộc họp (\(m.summary.keyPoints.count))", color: indigo) {
                            ForEach(m.summary.keyPoints, id: \.self) { pt in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("•").foregroundStyle(cyan).fontWeight(.bold)
                                    Text(pt).font(.caption).foregroundStyle(.white)
                                }
                            }
                        }
                    }

                    // 3. Decisions
                    if !m.summary.decisions.isEmpty {
                        sectionCard(title: "Quyết định đã chốt (\(m.summary.decisions.count))", color: emerald) {
                            ForEach(m.summary.decisions, id: \.self) { dec in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(emerald)
                                        .font(.caption)
                                        .padding(.top, 2)
                                    Text(dec).font(.caption).foregroundStyle(.white)
                                }
                            }
                        }
                    }

                    // 4. Interactive Action Items Checklist
                    if !m.summary.actionItems.isEmpty {
                        sectionCard(title: "Đầu việc cần làm (\(m.summary.actionItems.count))", color: cyan) {
                            ForEach(m.summary.actionItems) { item in
                                Button {
                                    store.toggleActionItem(meetingId: m.id, actionId: item.id)
                                } label: {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: item.isDone ? "checkmark.square.fill" : "square")
                                            .foregroundStyle(item.isDone ? emerald : cyan)
                                            .font(.subheadline)
                                        Text(item.text)
                                            .font(.caption)
                                            .foregroundStyle(item.isDone ? .white.opacity(0.45) : .white)
                                            .strikethrough(item.isDone)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }

                    // 5. Risks
                    if !m.summary.risks.isEmpty {
                        sectionCard(title: "Lưu ý & Rủi ro (\(m.summary.risks.count))", color: amber) {
                            ForEach(m.summary.risks, id: \.self) { risk in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(amber)
                                        .font(.caption)
                                        .padding(.top, 2)
                                    Text(risk).font(.caption).foregroundStyle(.white)
                                }
                            }
                        }
                    }

                    // 6. Bookmarks
                    if !m.bookmarks.isEmpty {
                        sectionCard(title: "Mốc đánh dấu quan trọng (\(m.bookmarks.count))", color: rose) {
                            ForEach(m.bookmarks) { bm in
                                Button {
                                    if audioFileURL != nil {
                                        store.playMeeting(m, atSeconds: bm.timestampSeconds)
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "bookmark.fill").foregroundStyle(rose).font(.caption)
                                        Text(TimeFormatters.formatDuration(bm.timestampSeconds))
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(cyan)
                                        Text(bm.note)
                                            .font(.caption)
                                            .foregroundStyle(.white)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                    }
                                }
                            }
                        }
                    }
                } else {
                    // Tab 2: Edit & Resummarize
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Tiêu đề cuộc họp")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        TextField("Tiêu đề", text: $editableTitle)
                            .padding(10)
                            .background(cardBg)
                            .clipShape(RoundedRectangle(cornerRadius: 12))

                        Text("Nội dung cuộc họp (có thể dán thêm hoặc chỉnh sửa rồi bấm Tóm tắt lại)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        TextEditor(text: $editableTranscript)
                            .scrollContentBackground(.hidden)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .frame(minHeight: 160)
                            .padding(10)
                            .background(cardBg)
                            .clipShape(RoundedRectangle(cornerRadius: 12))

                        Button {
                            store.updateMeeting(meetingId: m.id, title: editableTitle, transcript: editableTranscript)
                            store.showToast("Đã cập nhật & tóm tắt lại ý chính!")
                            selectedSubTab = 0
                        } label: {
                            Label("Lưu & Tóm tắt lại ý chính", systemImage: "sparkles")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(LinearGradient(colors: [indigo, cyan], startPoint: .leading, endPoint: .trailing))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }

                        if !m.segments.isEmpty {
                            sectionCard(title: "Mốc thời gian lời nói (Chạm để tua)", color: cyan) {
                                ForEach(m.segments) { seg in
                                    Button {
                                        if audioFileURL != nil {
                                            store.playMeeting(m, atSeconds: seg.timestampSeconds)
                                        }
                                    } label: {
                                        HStack(alignment: .top, spacing: 8) {
                                            Text(TimeFormatters.formatDuration(seg.timestampSeconds))
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(cyan)
                                            Text(seg.text)
                                                .font(.caption)
                                                .foregroundStyle(.white)
                                                .multilineTextAlignment(.leading)
                                            Spacer()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = markdown
                    store.showToast("Đã sao chép biên bản cuộc họp!")
                } label: {
                    Image(systemName: "doc.on.doc")
                }

                ShareLink(item: markdown, subject: Text(m.title)) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }

    private func sectionCard<Content: View>(title: String, color: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(color)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBg)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(color.opacity(0.30), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
