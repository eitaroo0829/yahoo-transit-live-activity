import SwiftUI

/// 使い方はNAVITIMEと同じ流れ:
/// Yahoo!乗換案内でルート詳細 → 共有 →「停車駅案内」で自動開始。
/// この画面は状態確認と手動開始・終了用。
struct ContentView: View {
    @ObservedObject private var engine = RouteEngine.shared
    @State private var pastedText = ""
    @State private var message: String?
    @State private var isLoading = false
    @State private var exitNotes: [String: String] = ExitNoteStore.all()
    @State private var newExitStation = ""
    @State private var newExitNote = ""
    @AppStorage(SavedRouteStore.lastKey) private var lastSharedText = ""
    @AppStorage(SavedRouteStore.regularKey) private var regularSharedText = ""
    @AppStorage(SavedRouteStore.regularNameKey) private var regularName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("使い方") {
                    Text("Yahoo!乗換案内でルート詳細を開き、共有から「停車駅案内」を選ぶと、ロック画面とDynamic Islandに表示が始まります。")
                        .font(.subheadline)
                }
                Section("状態") {
                    HStack {
                        Text(engine.isRunning ? "表示中" : "停止中")
                        Spacer()
                        if engine.isRunning {
                            Button("表示を終了", role: .destructive) { engine.stop() }
                        }
                    }
                    if let delay = engine.delayInfo {
                        Text(delay.message)
                            .font(.caption)
                            .foregroundStyle(delay.isDelayed ? .red : .secondary)
                    }
                }
                Section("ワンタップ開始") {
                    if !regularSharedText.isEmpty {
                        Button("\(regularName.isEmpty ? "定期区間" : regularName)を開始") {
                            Task { await startSaved(regularSharedText) }
                        }
                        .disabled(isLoading)
                    }
                    if !lastSharedText.isEmpty {
                        Button("前回の経路を再開") {
                            Task { await startSaved(lastSharedText) }
                        }
                        .disabled(isLoading)
                    }
                    if regularSharedText.isEmpty && lastSharedText.isEmpty {
                        Text("一度共有から開始すると、ここから再開できます")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("保存した経路は今日の同じ時刻で開始します")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("降車駅の出口メモ") {
                    ForEach(exitNotes.keys.sorted(), id: \.self) { station in
                        HStack {
                            Text(station).bold()
                            Text(exitNotes[station] ?? "")
                            Spacer()
                            Button("削除", role: .destructive) {
                                exitNotes.removeValue(forKey: station)
                                ExitNoteStore.save(exitNotes)
                            }
                            .font(.caption)
                        }
                    }
                    TextField("駅名（例：渋谷）", text: $newExitStation)
                    TextField("出口メモ（例：ハチ公口）", text: $newExitNote)
                    Button("出口メモを登録") {
                        let station = newExitStation.trimmingCharacters(in: .whitespaces)
                        let note = newExitNote.trimmingCharacters(in: .whitespaces)
                        guard !station.isEmpty, !note.isEmpty else { return }
                        exitNotes[station] = note
                        ExitNoteStore.save(exitNotes)
                        newExitStation = ""
                        newExitNote = ""
                    }
                    .disabled(newExitStation.isEmpty || newExitNote.isEmpty)
                }
                Section("共有テキストを貼って開始") {
                    TextEditor(text: $pastedText)
                        .frame(minHeight: 120)
                    Button(isLoading ? "読み取り中…" : "ロック画面にルート案内を表示") {
                        Task { await startFromPaste() }
                    }
                    .disabled(pastedText.isEmpty || isLoading)
                    TextField("定期区間の名前（例：通勤）", text: $regularName)
                    Button("貼ったテキストを定期区間として保存") {
                        regularSharedText = pastedText
                        message = "定期区間として保存しました"
                    }
                    .disabled(pastedText.isEmpty)
                }
                if let message {
                    Section { Text(message).font(.caption) }
                }
            }
            .navigationTitle("停車駅案内")
            .onOpenURL { url in Task { await consumeShare(url: url) } }
        }
    }

    private func startSaved(_ text: String) async {
        isLoading = true
        defer { isLoading = false }
        if let route = await YahooShareParser.fetchRoute(sharedText: text) {
            let shifted = route.shiftedToToday()
            engine.start(route: shifted)
            message = "\(shifted.departText) → \(shifted.arriveText) の案内を表示しました"
        } else {
            message = "保存した経路を読み取れませんでした"
        }
    }

    private func startFromPaste() async {
        isLoading = true
        defer { isLoading = false }
        SavedRouteStore.saveLast(pastedText)
        if let route = await YahooShareParser.fetchRoute(sharedText: pastedText) {
            engine.start(route: route)
            message = "\(route.departText) → \(route.arriveText) の案内を表示しました"
        } else {
            message = "ルートを読み取れませんでした。Yahoo!乗換案内の共有テキスト全体を貼ってください"
        }
    }

    private func consumeShare(url: URL) async {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let shared = components?.queryItems?.first(where: { $0.name == "text" })?.value,
              !shared.isEmpty else { return }
        pastedText = shared
        await startFromPaste()
    }
}
