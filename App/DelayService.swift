import Foundation

/// 遅延チェックは停車駅案内とは別系統で行う。
/// Yahoo!路線情報の運行情報を対象路線について定期確認し、
/// 遅延があれば停車時刻をずらして表示へ反映、乗換に影響する場合は通知する。
/// 確認間隔は乗車中5分ごと、乗換30分前からは2分ごと（通信量を抑える）。
struct DelayInfo {
    var lineName: String
    var isDelayed: Bool
    var isSuspended: Bool
    var message: String
    var estimatedDelayMinutes: Int?
}

enum DelayService {
    /// Yahoo!路線情報の運行情報ページから対象路線の状況を読む。
    /// 取得は1路線1回に限定し、結果は端末内でのみ使う。
    static func check(lineName: String) async -> DelayInfo? {
        guard let url = URL(string: "https://transit.yahoo.co.jp/diainfo/area/4") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8) else { return nil }
        return parse(html: html, lineName: lineName)
    }

    static func parse(html: String, lineName: String) -> DelayInfo {
        // 路線名の近傍にある運行状況の文言で判定する。
        // 判定できない場合は「遅延なし」と断定せず message に未確認と残す。
        let text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        guard let range = text.range(of: lineName) else {
            return DelayInfo(lineName: lineName, isDelayed: false, isSuspended: false,
                             message: "運行情報を確認できませんでした", estimatedDelayMinutes: nil)
        }
        let window = String(text[range.lowerBound...].prefix(300))
        let suspended = window.contains("運転見合わせ") || window.contains("運休")
        let delayed = suspended || window.contains("遅延") || window.contains("遅れ")
        var minutes: Int? = nil
        if let match = window.range(of: #"約?(\d+)分"# , options: .regularExpression) {
            minutes = Int(window[match].filter(\.isNumber))
        }
        return DelayInfo(
            lineName: lineName,
            isDelayed: delayed,
            isSuspended: suspended,
            message: delayed ? window.trimmingCharacters(in: .whitespacesAndNewlines) : "平常運転",
            estimatedDelayMinutes: minutes
        )
    }
}
