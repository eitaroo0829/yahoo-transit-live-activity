import ActivityKit
import SwiftUI

/// NAVITIMEと同じ使い勝手:
/// ルート検索 → ルート詳細 →「ロック画面にルート案内を表示」ボタン（自動起動も可）
/// → ロック画面/Dynamic Islandで停車駅案内 → 到着5分後に自動終了。
/// ルートデータはYahoo!路線情報から取得する（YahooRouteService）。
struct ContentView: View {
    @State private var from = "日吉"
    @State private var to = ""
    @State private var routes: [RouteCandidate] = []
    @State private var selected: RouteCandidate?
    @AppStorage("autoStartLiveActivity") private var autoStart = true
    @StateObject private var shareEngine = RouteEngine()
    @State private var shareMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("ルート検索") {
                    TextField("出発駅", text: $from)
                    TextField("到着駅", text: $to)
                    Button("検索") {
                        Task { routes = await YahooRouteService.search(from: from, to: to) }
                    }
                }
                Section("検索結果") {
                    ForEach(routes) { route in
                        Button {
                            selected = route
                        } label: {
                            VStack(alignment: .leading) {
                                Text("\(route.departText) → \(route.arriveText)")
                                    .font(.headline)
                                Text(route.summary).font(.caption)
                            }
                        }
                    }
                }
                Section {
                    Toggle("ルート詳細を開いたら自動で表示", isOn: $autoStart)
                }
            }
            .navigationTitle("停車駅案内")
            .sheet(item: $selected) { route in
                RouteDetailView(route: route, autoStart: autoStart)
            }
            .onOpenURL { url in Task { await consumeShare(url: url) } }
            .alert("共有ルート", isPresented: .constant(shareMessage != nil)) {
                Button("OK") { shareMessage = nil }
            } message: {
                Text(shareMessage ?? "")
            }
        }
    }
}

struct RouteDetailView: View {
    let route: RouteCandidate
    let autoStart: Bool
    @StateObject private var engine = RouteEngine()

    var body: some View {
        VStack(spacing: 16) {
            Text("\(route.departText) → \(route.arriveText)").font(.title2.bold())
            Text(route.summary)
            Button("ロック画面にルート案内を表示") {
                engine.start(route: route)
            }
            .buttonStyle(.borderedProminent)
            Button("表示を終了", role: .destructive) {
                engine.stop()
            }
        }
        .padding()
        .task {
            // NAVITIME同様、詳細画面を少し見ていると自動起動（設定でオフ可）
            if autoStart {
                try? await Task.sleep(for: .seconds(3))
                engine.start(route: route)
            }
        }
    }
}


extension ContentView {
    /// Yahoo!乗換案内から共有されたルートを受け取り、自動で表示を開始する。
    func consumeShare(url: URL) async {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let shared = components?.queryItems?.first(where: { $0.name == "text" })?.value,
              !shared.isEmpty else { return }
        guard let url = YahooShareParser.routeURL(from: shared) else {
            shareMessage = "共有内容からルートURLを見つけられませんでした"
            return
        }
        if let route = await YahooShareParser.fetchRoute(url: url) {
            shareEngine.start(route: route)
            shareMessage = "ロック画面に停車駅案内を表示しました"
        } else {
            shareMessage = "ルートを読み取れませんでした。Yahoo!乗換案内の共有からもう一度お試しください"
        }
    }
}
