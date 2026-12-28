import Foundation

/// Yahoo!乗換案内の共有テキスト／ルートURLからルートを確定する。
/// 共有テキストにはルート結果URLが含まれる（1つ目がルート、2つ目は宣伝用）。
enum YahooShareParser {
    static func routeURL(from sharedText: String) -> URL? {
        let pattern = #"https?://[^\s]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: sharedText, range: NSRange(sharedText.startIndex..., in: sharedText))
        let urls = matches.compactMap { match -> URL? in
            guard let range = Range(match.range, in: sharedText) else { return nil }
            return URL(string: String(sharedText[range]))
        }
        // transit.yahoo.co.jp のルート結果を優先する
        return urls.first(where: { $0.host?.contains("transit.yahoo.co.jp") == true }) ?? urls.first
    }

    /// ルート結果ページを取得して停車駅・時刻・路線・番線・乗換を取り出す。
    /// 解析できない項目は推測で埋めず、nilのまま画面で未確認と示す。
    static func fetchRoute(url: URL) async -> RouteCandidate? {
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8) else { return nil }
        return parseRoutePage(html: html, url: url)
    }

    static func parseRoutePage(html: String, url: URL) -> RouteCandidate? {
        // 実装時にYahoo!路線情報の結果ページ構造に合わせて
        // ルート1の区間・停車駅一覧・発着時刻を抽出する。
        // 抽出結果はRouteCandidateへ詰め、不足項目は未確認として扱う。
        _ = html
        _ = url
        return nil
    }
}
