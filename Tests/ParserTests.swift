import XCTest
@testable import YahooTransit

final class ParserTests: XCTestCase {
    // 実物の共有テキスト（2026-12-28、日吉→渋谷、乗換1回）
    let sample = """
    日吉(神奈川県) ⇒ 渋谷
    2026年12月28日(月)
    14:22 ⇒ 14:39
    ------------------------------
    ■日吉(神奈川県)
    ↓ 14:22〜14:25
    ↓ 東急目黒線 浦和美園行
    ↓ 3番線発 → 3番線着
    ■武蔵小杉
    ↓ 14:26〜14:39
    ↓ 東急東横線特急 森林公園行
    ↓ 4番線発 → 5番線着
    ■渋谷
    ★PC・スマホでこの検索結果を見る
    https://yahoo.jp/Ycjt97
    [Yahoo!乗換案内]
    ↓ アプリのダウンロードはこちらから
    https://transit.yahoo.co.jp/smartphone/app/
    """

    func testShareTextTwoLegs() {
        let route = YahooShareParser.parseShareText(sample)
        XCTAssertEqual(route?.legs.count, 2)
        XCTAssertEqual(route?.legs[0].stations, ["日吉", "武蔵小杉"])
        XCTAssertEqual(route?.legs[0].platform, "3")
        XCTAssertEqual(route?.legs[1].trainType, "特急")
        XCTAssertEqual(route?.legs[1].platform, "4")
        XCTAssertEqual(route?.departText, "14:22")
        XCTAssertEqual(route?.arriveText, "14:39")
    }

    func testRouteURLPrefersShortLink() {
        XCTAssertEqual(YahooShareParser.extractRouteURL(from: sample)?.absoluteString,
                       "https://yahoo.jp/Ycjt97")
    }

    func testNoTransfer() {
        let text = """
        2026年12月28日(月)
        ■日吉
        ↓ 10:00〜10:17
        ↓ 東急東横線各駅停車 渋谷行
        ↓ 1番線発 → 2番線着
        ■渋谷
        """
        let route = YahooShareParser.parseShareText(text)
        XCTAssertEqual(route?.legs.count, 1)
        XCTAssertEqual(route?.legs[0].trainType, "各駅停車")
    }

    func testMidnightCrossing() {
        let text = """
        2026年12月28日(月)
        ■渋谷
        ↓ 23:55〜0:20
        ↓ 東急東横線各駅停車 元町・中華街行
        ■日吉
        """
        let route = YahooShareParser.parseShareText(text)
        XCTAssertEqual(route?.legs.count, 1)
        XCTAssertTrue((route?.legs[0].arriveDate ?? .distantPast) >
                      (route?.legs[0].departDate ?? .distantFuture))
    }

    func testInvalidText() {
        XCTAssertNil(YahooShareParser.parseShareText("ただの文章"))
    }

    func testExtractCoordinates() {
        // 実ページ相当の地図リンク断片（日吉・武蔵小杉・渋谷の順）
        let html = """
        <a href="https://map.yahoo.co.jp/place?gid=&amp;lon=139.64675555074925&amp;lat=35.553058121091595&amp;zoom=16&amp;.f=transit">日吉</a>
        <a href="https://map.yahoo.co.jp/place?gid=&amp;lon=139.66122519253483&amp;lat=35.57533220735877&amp;zoom=16&amp;.f=transit">武蔵小杉</a>
        <a href="https://map.yahoo.co.jp/place?gid=&amp;lon=139.70177279555548&amp;lat=35.658516119333086&amp;zoom=16&amp;.f=transit">渋谷</a>
        <a href="https://map.yahoo.co.jp/place?gid=">座標なし</a>
        """
        let coords = YahooShareParser.extractCoordinates(html: html)
        XCTAssertEqual(coords.count, 3)
        XCTAssertEqual(coords[0].latitude, 35.553058121091595, accuracy: 0.000001)
        XCTAssertEqual(coords[0].longitude, 139.64675555074925, accuracy: 0.000001)
        XCTAssertEqual(coords[2].latitude, 35.658516119333086, accuracy: 0.000001)
        var route = YahooShareParser.parseShareText(sample)!
        route.applyCoordinates(coords)
        XCTAssertEqual(route.legs[0].fromCoordinate, coords[0])
        XCTAssertEqual(route.legs[0].toCoordinate, coords[1])
        XCTAssertEqual(route.legs[1].toCoordinate, coords[2])
        // 数が合わない場合は割り当てない
        var route2 = YahooShareParser.parseShareText(sample)!
        route2.applyCoordinates([coords[0]])
        XCTAssertNil(route2.legs[0].fromCoordinate)
    }

    func testGeoProjection() {
        let from = StationCoordinate(latitude: 35.553058121091595, longitude: 139.64675555074925)
        let to = StationCoordinate(latitude: 35.57533220735877, longitude: 139.66122519253483)
        let mid = GeoProjection.project(
            latitude: (from.latitude + to.latitude) / 2,
            longitude: (from.longitude + to.longitude) / 2, from: from, to: to)
        XCTAssertEqual(mid.fraction, 0.5, accuracy: 0.01)
        XCTAssertLessThan(mid.distanceMeters, 100)
        // 線分から大きく離れた地点（約10km北）
        let far = GeoProjection.project(
            latitude: from.latitude + 0.09, longitude: from.longitude, from: from, to: to)
        XCTAssertGreaterThan(far.distanceMeters, 3000)
    }

    func testLateNight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        func date(hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: hour))!
        }
        XCTAssertTrue(RouteEngine.isLateNight(arrival: date(hour: 23)))
        XCTAssertTrue(RouteEngine.isLateNight(arrival: date(hour: 1)))
        XCTAssertFalse(RouteEngine.isLateNight(arrival: date(hour: 22)))
        XCTAssertFalse(RouteEngine.isLateNight(arrival: date(hour: 14)))
    }

    func testStopStationsApply() {
        var route = YahooShareParser.parseShareText(sample)!
        route.applyStopStations([
            .init(fromStation: "日吉", stops: [("元住吉", "14:24")]),
            .init(fromStation: "武蔵小杉", stops: [("自由が丘", "14:31"), ("中目黒", "14:36")]),
        ])
        XCTAssertEqual(route.legs[0].stations, ["日吉", "元住吉", "武蔵小杉"])
        XCTAssertEqual(route.legs[1].stations, ["武蔵小杉", "自由が丘", "中目黒", "渋谷"])
        XCTAssertEqual(route.legs[1].stopDates.count, 4)
    }
}
