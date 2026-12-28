import SwiftUI

/// 使い方はNAVITIMEと同じ流れ:
/// Yahoo!乗換案内でルート詳細 → 共有 →「停車駅案内」で自動開始。
/// この画面は状態確認と手動開始・終了用。
struct ContentView: View {
    @ObservedObject private var engine = RouteEngine.shared
    @State private var pastedText = ""
    @State private var message: String?
    @State private var isLoading = false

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
                Section("共有テキストを貼って開始") {
                    TextEditor(text: $pastedText)
                        .frame(minHeight: 120)
                    Button(isLoading ? "読み取り中…" : "ロック画面にルート案内を表示") {
                        Task { await startFromPaste() }
                    }
                    .disabled(pastedText.isEmpty || isLoading)
                }
                if let message {
                    Section { Text(message).font(.caption) }
                }
            }
            .navigationTitle("停車駅案内")
            .onOpenURL { url in Task { await consumeShare(url: url) } }
        }
    }

    private func startFromPaste() async {
        isLoading = true
        defer { isLoading = false }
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
