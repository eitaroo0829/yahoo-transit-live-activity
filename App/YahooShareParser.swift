import Foundation

/// Yahoo!乗換案内の共有テキストからルートを確定する。
/// 共有テキストの実物（2026-12-28確認）:
/// - 区間ごとに「■駅名 / ↓ HH:mm〜HH:mm / ↓ 路線 種別 行き先 / ↓ N番線発 → M番線着」
/// - ルートURLは https://yahoo.jp/xxxx の短縮URL（1つ目）
/// 途中停車駅は共有テキストに無いため、ルートURL先ページの
/// __NEXT_DATA__ JSON（edgeInfoList.stopStationList）から取る。
/// 取得できない場合は区間の発着駅のみで表示する（推測で埋めない）。
enum YahooShareParser {
    static func extractRouteURL(from sharedText: String) -> URL? {
        let pattern = #"https?://[^\s]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: sharedText, range: NSRange(sharedText.startIndex..., in: sharedText))
        let urls = matches.compactMap { match -> URL? in
            guard let range = Range(match.range, in: sharedText) else { return nil }
            return URL(string: String(sharedText[range]))
        }
        // 宣伝用URL（transit.yahoo.co.jp/smartphone/app/）を除き、最初のURLをルートとする
        return urls.first(where: { !$0.absoluteString.contains("/smartphone/app") }) ?? urls.first
    }

    /// 共有テキストを解析し、停車駅をページから補って候補を返す。
    static func fetchRoute(sharedText: String) async -> RouteCandidate? {
        guard var candidate = parseShareText(sharedText) else { return nil }
        if let url = extractRouteURL(from: sharedText) {
            candidate.routeURL = url.absoluteString
            if let html = await fetchHTML(url: url) {
                if let stops = parseStopStations(html: html) {
                    candidate.applyStopStations(stops)
                }
                candidate.applyCoordinates(extractCoordinates(html: html))
            }
        }
        return candidate
    }

    static func fetchRoute(url: URL) async -> RouteCandidate? {
        guard let html = await fetchHTML(url: url) else { return nil }
        return parseRoutePage(html: html, url: url)
    }

    // MARK: - 共有テキスト解析

    static func parseShareText(_ text: String, now: Date = Date()) -> RouteCandidate? {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        // 日付「2026年12月28日(月)」
        var baseDate = Calendar.current.startOfDay(for: now)
        if let dateLine = lines.first(where: { $0.contains("年") && $0.contains("月") && $0.contains("日") }),
           let parsed = parseJapaneseDate(dateLine) {
            baseDate = parsed
        }
        var legs: [RouteLeg] = []
        var stationNames: [String] = []
        var pending: (depart: Date, arrive: Date, line: String, platform: String?)?
        var dayOffset = 0
        var lastMinutes = -1

        func date(forTime time: String) -> Date? {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return nil }
            let minutes = parts[0] * 60 + parts[1]
            if minutes < lastMinutes - 720 { dayOffset += 1 } // 日付跨ぎ
            lastMinutes = minutes
            return baseDate.addingTimeInterval(TimeInterval((dayOffset * 1440 + minutes) * 60))
        }

        for line in lines {
            if line.hasPrefix("■") {
                let name = cleanStationName(String(line.dropFirst()))
                if let p = pending, let from = stationNames.last {
                    legs.append(RouteLeg(
                        lineLabel: p.line, trainType: trainType(from: p.line),
                        stations: [from, name],
                        stopDates: [p.depart, p.arrive],
                        platform: p.platform))
                    pending = nil
                }
                stationNames.append(name)
            } else if line.hasPrefix("↓") {
                let body = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                if let range = body.range(of: #"(\d{1,2}:\d{2})〜(\d{1,2}:\d{2})"#, options: .regularExpression) {
                    let times = String(body[range]).components(separatedBy: "〜")
                    if times.count == 2, let d = date(forTime: times[0]), let a = date(forTime: times[1]) {
                        pending = (d, a, "", nil)
                    }
                } else if body.contains("番線発") {
                    pending?.platform = body.components(separatedBy: "番線").first
                } else if !body.isEmpty, pending != nil, pending?.line.isEmpty == true {
                    pending?.line = body
                }
            }
        }
        guard let first = legs.first, let last = legs.last else { return nil }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "ja_JP")
        fmt.timeZone = TimeZone(identifier: "Asia/Tokyo")
        fmt.dateFormat = "HH:mm"
        return RouteCandidate(
            departText: fmt.string(from: first.stopDates.first ?? now),
            arriveText: fmt.string(from: last.stopDates.last ?? now),
            summary: legs.map(\.lineLabel).joined(separator: " → "),
            legs: legs,
            routeURL: "")
    }

    // MARK: - ルートページ解析（途中停車駅）

    struct EdgeStops {
        var fromStation: String
        var stops: [(name: String, departure: String)]
    }

    static func fetchStopStations(url: URL) async -> [EdgeStops]? {
        guard let html = await fetchHTML(url: url) else { return nil }
        return parseStopStations(html: html)
    }

    static func parseStopStations(html: String) -> [EdgeStops]? {
        guard let json = nextDataJSON(html: html),
              let props = json["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let navi = pageProps["naviSearchParam"] as? [String: Any],
              let features = navi["featureInfoList"] as? [[String: Any]],
              let feature = features.first,
              let edges = feature["edgeInfoList"] as? [[String: Any]] else { return nil }
        // 最後のedgeは到着駅でstopStationListが重複するため除く
        return edges.dropLast().map { edge in
            let stops = (edge["stopStationList"] as? [[String: Any]] ?? []).compactMap { stop -> (String, String)? in
                guard let name = stop["name"] as? String else { return nil }
                return (cleanStationName(name), stop["departureTime"] as? String ?? "")
            }
            return EdgeStops(
                fromStation: cleanStationName(edge["stationName"] as? String ?? ""),
                stops: stops.map { (name: $0.0, departure: $0.1) })
        }
    }

    static func parseRoutePage(html: String, url: URL) -> RouteCandidate? {
        guard let json = nextDataJSON(html: html),
              let props = json["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let navi = pageProps["naviSearchParam"] as? [String: Any],
              let features = navi["featureInfoList"] as? [[String: Any]],
              let feature = features.first,
              let edges = feature["edgeInfoList"] as? [[String: Any]],
              edges.count >= 2 else { return nil }
        let today = Calendar.current.startOfDay(for: Date())
        func date(_ time: String) -> Date? {
            let p = time.split(separator: ":").compactMap { Int($0) }
            guard p.count == 2 else { return nil }
            return today.addingTimeInterval(TimeInterval((p[0] * 60 + p[1]) * 60))
        }
        var legs: [RouteLeg] = []
        for index in 0..<(edges.count - 1) {
            let edge = edges[index]
            let next = edges[index + 1]
            let from = cleanStationName(edge["stationName"] as? String ?? "")
            let to = cleanStationName(next["stationName"] as? String ?? "")
            let rail = (edge["railName"] as? String ?? "")
                .replacingOccurrences(of: "・", with: " ")
            let times = edge["timeInfo"] as? [[String: Any]] ?? []
            let departText = times.last?["time"] as? String ?? ""
            let nextTimes = next["timeInfo"] as? [[String: Any]] ?? []
            let arriveText = nextTimes.first?["time"] as? String ?? ""
            guard let depart = date(departText), let arrive = date(arriveText) else { continue }
            var stations = [from]
            var stopDates = [depart]
            for stop in edge["stopStationList"] as? [[String: Any]] ?? [] {
                if let name = stop["name"] as? String,
                   let dep = stop["departureTime"] as? String, let d = date(dep) {
                    stations.append(cleanStationName(name))
                    stopDates.append(d)
                }
            }
            stations.append(to)
            stopDates.append(arrive)
            let platform = (edge["ridingPositionInfo"] as? [String: Any])?["departure"] as? [String]
            legs.append(RouteLeg(
                lineLabel: rail, trainType: trainType(from: rail),
                stations: stations, stopDates: stopDates,
                platform: platform?.first))
        }
        guard let first = legs.first, let last = legs.last else { return nil }
        let fmt = DateFormatter()
        fmt.timeZone = TimeZone(identifier: "Asia/Tokyo")
        fmt.dateFormat = "HH:mm"
        var candidate = RouteCandidate(
            departText: fmt.string(from: first.stopDates.first ?? Date()),
            arriveText: fmt.string(from: last.stopDates.last ?? Date()),
            summary: legs.map(\.lineLabel).joined(separator: " → "),
            legs: legs,
            routeURL: url.absoluteString)
        candidate.applyCoordinates(extractCoordinates(html: html))
        return candidate
    }

    /// 経路ページ内の地図リンク（map.yahoo.co.jp/place?lon=...&lat=...）から
    /// 駅座標を出現順に取り出す。区間端点駅の順に並ぶ（実測確認済み）。
    static func extractCoordinates(html: String) -> [StationCoordinate] {
        let pattern = #"map\.yahoo\.co\.jp/place\?[^<>]*?lon=([0-9.]+)(?:&amp;|&)lat=([0-9.]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var result: [StationCoordinate] = []
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard match.numberOfRanges == 3,
                  let lonRange = Range(match.range(at: 1), in: html),
                  let latRange = Range(match.range(at: 2), in: html),
                  let lon = Double(html[lonRange]), let lat = Double(html[latRange])
            else { continue }
            let coord = StationCoordinate(latitude: lat, longitude: lon)
            if result.last != coord { result.append(coord) }
        }
        return result
    }

    // MARK: - 共通

    private static func fetchHTML(url: URL) async -> String? {
        // 共有テキスト中の任意URLを開かない。Yahoo系ホストのみ許可する
        let allowedHosts = ["yahoo.jp", "transit.yahoo.co.jp", "approach.yahoo.co.jp"]
        guard url.scheme == "https", let host = url.host,
              allowedHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func nextDataJSON(html: String) -> [String: Any]? {
        guard let start = html.range(of: "<script id=\"__NEXT_DATA__\""),
              let open = html.range(of: ">", range: start.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex),
              let data = String(html[open.upperBound..<close.lowerBound]).data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return json
    }

    static func cleanStationName(_ name: String) -> String {
        // 「日吉(神奈川県)」→「日吉」
        name.components(separatedBy: "(").first?
            .trimmingCharacters(in: .whitespaces) ?? name
    }

    static func trainType(from lineLabel: String) -> String {
        for type in ["特急", "快速急行", "急行", "準急", "快速", "通勤快速", "各駅停車", "普通"] {
            if lineLabel.contains(type) { return type }
        }
        return ""
    }

    private static func parseJapaneseDate(_ line: String) -> Date? {
        let pattern = #"(\d{4})年(\d{1,2})月(\d{1,2})日"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              match.numberOfRanges == 4 else { return nil }
        let values = (1...3).compactMap { i -> Int? in
            guard let range = Range(match.range(at: i), in: line) else { return nil }
            return Int(line[range])
        }
        guard values.count == 3 else { return nil }
        var components = DateComponents()
        components.year = values[0]
        components.month = values[1]
        components.day = values[2]
        components.timeZone = TimeZone(identifier: "Asia/Tokyo")
        return Calendar(identifier: .gregorian).date(from: components)
    }
}
