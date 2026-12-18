import SwiftUI

struct RecordView: View {
    @ObservedObject var store: MeetingStore
    let onOpenSavedMeeting: (MeetingRecord) -> Void

    @State private var showBookmarkSheet = false
    @State private var customBookmarkNote = ""

    private let indigo = Color(red: 0.39, green: 0.40, blue: 0.95)
    private let cyan = Color(red: 0.02, green: 0.71, blue: 0.83)
    private let emerald = Color(red: 0.06, green: 0.73, blue: 0.51)
    private let rose = Color(red: 0.96, green: 0.25, blue: 0.37)
    private let bg = Color(red: 0.04, green: 0.06, blue: 0.10)
    private let cardBg = Color(red: 0.09, green: 0.12, blue: 0.20)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Header
                VStack(alignment: .leading, spacing: 3) {
                    Text("MeetNote AI")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Ghi âm cuộc họp & tóm tắt cục bộ (Không cần API key)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                }

                // Quick toggles
                HStack(spacing: 8) {
                    Button {
                        if !store.isRecording {
                            store.selectedLanguage = (store.selectedLanguage == .vietnamese) ? .english : .vietnamese
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                                .foregroundStyle(cyan)
                            Text(store.selectedLanguage.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(cardBg)
                        .overlay(Capsule().stroke(indigo.opacity(0.55), lineWidth: 1))
                        .clipShape(Capsule())
                    }
                    .disabled(store.isRecording)

                    Button {
                        store.liveSttEnabled.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "waveform.and.mic")
                            Text(store.liveSttEnabled ? "Ghi lời trực tiếp: BẬT" : "Ghi lời trực tiếp: TẮT")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(store.liveSttEnabled ? emerald : .white.opacity(0.65))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(store.liveSttEnabled ? emerald.opacity(0.18) : cardBg)
                        .overlay(Capsule().stroke(store.liveSttEnabled ? emerald : Color.white.opacity(0.14), lineWidth: 1))
                        .clipShape(Capsule())
                    }
                }

                // Meeting Title Input
                TextField("Tên cuộc họp (tự đặt theo ngày giờ nếu để trống)...", text: $store.draftTitle)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(cardBg)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.12), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                // Main Studio Recording Card
                VStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.isRecording ? (store.isPaused ? Color.orange : rose) : emerald)
                            .frame(width: 9, height: 9)
                        Text(
                            store.isRecording
                                ? (store.isPaused ? "ĐÃ TẠM DỪNG" : "ĐANG GHI ÂM • Tắt màn hình vẫn ghi")
                                : "SẴN SÀNG GHI ÂM CUỘC HỌP"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.72))
                    }

                    Text(TimeFormatters.formatDuration(store.elapsedSeconds))
                        .font(.system(size: 46, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)

                    // Live Waveform Visualizer
                    HStack(spacing: 3) {
                        ForEach(0..<store.waveform.count, id: \.self) { idx in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(
                                    (store.isRecording && !store.isPaused)
                                        ? AnyShapeStyle(LinearGradient(colors: [indigo, cyan], startPoint: .bottom, endPoint: .top))
                                        : AnyShapeStyle(Color.white.opacity(0.16))
                                )
                                .frame(maxWidth: .infinity)
                                .frame(height: max(4, 44 * store.waveform[idx]))
                        }
                    }
                    .frame(height: 46)
                    .padding(.horizontal, 4)

                    // Controls
                    if !store.isRecording {
                        Button {
                            store.requestPermissionsAndStartRecording()
                        } label: {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 32, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 78, height: 78)
                                .background(
                                    LinearGradient(colors: [rose, Color(red: 0.92, green: 0.28, blue: 0.60)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                )
                                .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 3))
                                .clipShape(Circle())
                                .shadow(color: rose.opacity(0.45), radius: 12, y: 4)
                        }

                        Text("Chạm để bắt đầu ghi âm & chuyển lời trực tiếp")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                    } else {
                        HStack(spacing: 24) {
                            // Pause / Resume
                            VStack(spacing: 5) {
                                Button {
                                    store.togglePauseRecording()
                                } label: {
                                    Image(systemName: store.isPaused ? "play.fill" : "pause.fill")
                                        .font(.title3)
                                        .foregroundStyle(.white)
                                        .frame(width: 52, height: 52)
                                        .background(Color.white.opacity(0.12))
                                        .clipShape(Circle())
                                }
                                Text(store.isPaused ? "Tiếp tục" : "Tạm dừng")
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.75))
                            }

                            // Stop & Summarize
                            VStack(spacing: 5) {
                                Button {
                                    let saved = store.stopAndSummarize()
                                    onOpenSavedMeeting(saved)
                                } label: {
                                    Image(systemName: "stop.fill")
                                        .font(.system(size: 28, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 72, height: 72)
                                        .background(
                                            LinearGradient(colors: [rose, Color(red: 0.92, green: 0.28, blue: 0.60)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                        )
                                        .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 3))
                                        .clipShape(Circle())
                                }
                                Text("Dừng & Tóm tắt")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(rose)
                            }

                            // Bookmark Highlight
                            VStack(spacing: 5) {
                                Button {
                                    showBookmarkSheet = true
                                } label: {
                                    Image(systemName: "bookmark.fill")
                                        .font(.title3)
                                        .foregroundStyle(cyan)
                                        .frame(width: 52, height: 52)
                                        .background(indigo.opacity(0.25))
                                        .overlay(Circle().stroke(indigo, lineWidth: 1))
                                        .clipShape(Circle())
                                }
                                Text("Đánh dấu (\(store.liveBookmarks.count))")
                                    .font(.caption2)
                                    .foregroundStyle(cyan)
                            }
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 22)
                        .stroke(store.isRecording ? rose.opacity(0.6) : Color.white.opacity(0.08), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 22))

                if let notice = store.sttNotice {
                    Text(notice)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }

                // Live Transcript OR Demo Card
                if store.isRecording {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Ghi chép lời nói trực tiếp (\(store.liveSegments.count) đoạn)", systemImage: "text.bubble.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)

                        VStack(alignment: .leading, spacing: 8) {
                            if store.liveSegments.isEmpty && store.livePartialText.isEmpty {
                                Text("Hãy bắt đầu nói — nội dung cuộc họp sẽ tự hiện thành chữ theo từng mốc thời gian và tóm tắt ngay khi bạn bấm Dừng.")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.65))
                                    .padding(.vertical, 12)
                            } else {
                                ForEach(store.liveSegments) { seg in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text(TimeFormatters.formatDuration(seg.timestampSeconds))
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(cyan)
                                        Text(seg.text)
                                            .font(.caption)
                                            .foregroundStyle(.white)
                                    }
                                }
                                if !store.livePartialText.isEmpty {
                                    Text("… \(store.livePartialText)")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(cardBg)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Tóm tắt thông minh 100% cục bộ", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(cyan)
                        Text("• Ghi âm nền chuẩn AAC (.m4a) ngay cả khi khóa màn hình iPhone.\n• Chuyển giọng nói trực tiếp bằng bộ nhận diện của iOS (Tiếng Việt / English) — tự nối phiên liên tục khi họp dài.\n• Tự trích xuất Ý chính, Quyết định đã chốt, Đầu việc cần làm & Rủi ro — miễn phí 100%, không cần API key.")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))

                        Button {
                            let demo = store.createSampleDemoMeeting()
                            onOpenSavedMeeting(demo)
                        } label: {
                            Label("Tạo biên bản mẫu để xem thử tóm tắt", systemImage: "sparkles")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.10))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(indigo.opacity(0.6), lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(14)
                    .background(cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(16)
        }
        .background(bg.ignoresSafeArea())
        .sheet(isPresented: $showBookmarkSheet) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Chọn nhanh hoặc nhập ghi chú tại mốc \(TimeFormatters.formatDuration(store.elapsedSeconds))")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))

                    let presets = ["Chốt phương án", "Deadline quan trọng", "Vấn đề cần xử lý", "Giao việc"]
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(presets, id: \.self) { p in
                            Button {
                                store.addLiveBookmark(note: p)
                                showBookmarkSheet = false
                            } label: {
                                Text(p)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(cyan)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(cardBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }

                    TextField("Ghi chú tùy chỉnh...", text: $customBookmarkNote)
                        .padding(12)
                        .background(cardBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                    Button {
                        store.addLiveBookmark(note: customBookmarkNote)
                        customBookmarkNote = ""
                        showBookmarkSheet = false
                    } label: {
                        Text("Lưu mốc đánh dấu")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(LinearGradient(colors: [indigo, cyan], startPoint: .leading, endPoint: .trailing))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    Spacer()
                }
                .padding(16)
                .background(bg.ignoresSafeArea())
                .navigationTitle("Đánh dấu ý chính")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Đóng") { showBookmarkSheet = false }
                    }
                }
            }
            .presentationDetents([.medium])
            .preferredColorScheme(.dark)
        }
    }
}
