import SwiftUI

struct ContentView: View {
    @ObservedObject var store = MeetingStore.shared

    @State private var selectedTab: Int = 0
    @State private var searchQuery: String = ""
    @State private var navPath: [String] = []

    private let indigo = Color(red: 0.39, green: 0.40, blue: 0.95)
    private let cyan = Color(red: 0.02, green: 0.71, blue: 0.83)
    private let emerald = Color(red: 0.06, green: 0.73, blue: 0.51)
    private let bg = Color(red: 0.04, green: 0.06, blue: 0.10)
    private let cardBg = Color(red: 0.09, green: 0.12, blue: 0.20)

    private var filteredMeetings: [MeetingRecord] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return store.meetings }
        return store.meetings.filter { m in
            m.title.localizedCaseInsensitiveContains(q) ||
                m.fullTranscript.localizedCaseInsensitiveContains(q) ||
                m.summary.overview.localizedCaseInsensitiveContains(q) ||
                m.summary.keywords.contains(where: { $0.localizedCaseInsensitiveContains(q) })
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                RecordView(store: store) { saved in
                    selectedTab = 1
                    navPath = [saved.id]
                }
                .tabItem {
                    Label("Ghi âm", systemImage: "mic.fill")
                }
                .tag(0)

                NavigationStack(path: $navPath) {
                    meetingsListView
                        .navigationTitle("Biên bản cuộc họp")
                        .navigationBarTitleDisplayMode(.inline)
                        .searchable(text: $searchQuery, prompt: "Tìm tiêu đề, từ khóa, nội dung...")
                        .navigationDestination(for: String.self) { meetingId in
                            MeetingDetailView(store: store, meetingId: meetingId)
                        }
                }
                .tabItem {
                    Label("Biên bản (\(store.meetings.count))", systemImage: "doc.text.fill")
                }
                .tag(1)
            }
            .tint(cyan)

            if let toast = store.toastMessage {
                Text(toast)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.12, green: 0.16, blue: 0.26).opacity(0.95))
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .clipShape(Capsule())
                    .padding(.bottom, 64)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
    }

    private var meetingsListView: some View {
        Group {
            if filteredMeetings.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 48))
                        .foregroundStyle(.white.opacity(0.35))
                    Text("Chưa có biên bản cuộc họp nào")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Chuyển sang tab Ghi âm để bắt đầu, hoặc tạo biên bản mẫu để xem thử.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button {
                        let demo = store.createSampleDemoMeeting()
                        navPath = [demo.id]
                    } label: {
                        Label("Tạo biên bản mẫu", systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(indigo.opacity(0.35))
                            .clipShape(Capsule())
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List {
                    ForEach(filteredMeetings) { m in
                        NavigationLink(value: m.id) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(m.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text("\(TimeFormatters.formatDate(m.createdAt))  •  \(TimeFormatters.formatDuration(m.durationSeconds))")
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.6))
                                if !m.summary.overview.isEmpty {
                                    Text(m.summary.overview)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.82))
                                        .lineLimit(2)
                                }
                                HStack(spacing: 6) {
                                    if !m.summary.keyPoints.isEmpty {
                                        statBadge("\(m.summary.keyPoints.count) ý chính", color: indigo)
                                    }
                                    if !m.summary.decisions.isEmpty {
                                        statBadge("\(m.summary.decisions.count) quyết định", color: emerald)
                                    }
                                    if !m.summary.actionItems.isEmpty {
                                        statBadge("\(m.summary.actionItems.count) đầu việc", color: cyan)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(cardBg)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.deleteMeeting(m)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .background(bg.ignoresSafeArea())
    }

    private func statBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.20))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
