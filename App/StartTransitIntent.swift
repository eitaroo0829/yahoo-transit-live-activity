import AppIntents
import Foundation

// ショートカットから呼ばれる開始用インテント。
// Yahoo!乗換案内の共有シート → ショートカット「停車駅案内」→ このインテント
// という流れで、アプリを前面に出さずにLive Activityを開始できる
// （LiveActivityIntentはバックグラウンド開始が公式に成立し、プッシュ不要）。
struct StartTransitIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "停車駅案内を開始"
    static var description = IntentDescription(
        "Yahoo!乗換案内の共有テキストを受け取り、ロック画面とDynamic Islandに停車駅案内を表示します。")

    @Parameter(title: "共有テキスト")
    var sharedText: String

    init() { sharedText = "" }
    init(sharedText: String) { self.sharedText = sharedText }

    func perform() async throws -> some IntentResult {
        guard let url = YahooShareParser.extractRouteURL(from: sharedText) else {
            return .result()
        }
        if let candidate = try? await YahooShareParser.fetchRoute(url: url) {
            await MainActor.run {
                RouteEngine.shared.start(candidate: candidate)
            }
        }
        return .result()
    }
}

struct TransitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartTransitIntent(),
            phrases: ["\(.applicationName)で停車駅案内を開始"],
            shortTitle: "停車駅案内を開始",
            systemImageName: "tram.fill")
    }
}
