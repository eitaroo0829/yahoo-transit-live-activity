import ActivityKit
import CoreLocation
import Foundation
import UIKit
import UserNotifications

struct StationCoordinate: Equatable {
    var latitude: Double
    var longitude: Double
}

struct RouteLeg {
    var lineLabel: String
    var trainType: String
    var stations: [String]
    var stopDates: [Date]
    var platform: String?
    var fromCoordinate: StationCoordinate?
    var toCoordinate: StationCoordinate?
    var departDate: Date { stopDates.first ?? Date() }
    var arriveDate: Date { stopDates.last ?? Date() }
    var alightStation: String { stations.last ?? "" }
}

struct RouteCandidate: Identifiable {
    let id = UUID()
    var departText: String
    var arriveText: String
    var summary: String
    var legs: [RouteLeg]
    var routeURL: String

    /// ページから取れた途中停車駅を各区間へ差し込む。
    mutating func applyStopStations(_ edges: [YahooShareParser.EdgeStops]) {
        for index in legs.indices where index < edges.count {
            let stops = edges[index].stops
            guard !stops.isEmpty, legs[index].stations.count == 2 else { continue }
            let base = Calendar.current.startOfDay(for: legs[index].departDate)
            var stations = [legs[index].stations[0]]
            var dates = [legs[index].departDate]
            for stop in stops {
                let parts = stop.departure.split(separator: ":").compactMap { Int($0) }
                guard parts.count == 2 else { continue }
                var date = base.addingTimeInterval(TimeInterval((parts[0] * 60 + parts[1]) * 60))
                if date < legs[index].departDate { date = date.addingTimeInterval(86400) }
                stations.append(stop.name)
                dates.append(date)
            }
            stations.append(legs[index].stations[1])
            dates.append(legs[index].arriveDate)
            legs[index].stations = stations
            legs[index].stopDates = dates
        }
    }

    /// 経路ページの地図リンク座標（区間端点駅の順）を各区間へ割り当てる。
    /// 数が区間数+1と一致しない場合は推測で割り当てない。
    mutating func applyCoordinates(_ coordinates: [StationCoordinate]) {
        guard coordinates.count == legs.count + 1 else { return }
        for index in legs.indices {
            legs[index].fromCoordinate = coordinates[index]
            legs[index].toCoordinate = coordinates[index + 1]
        }
    }

    /// 保存した定期区間を今日の同じ時刻へずらす。
    func shiftedToToday(now: Date = Date()) -> RouteCandidate {
        guard let first = legs.first?.departDate else { return self }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: first),
            to: calendar.startOfDay(for: now)).day ?? 0
        guard days != 0 else { return self }
        var copy = self
        let delta = TimeInterval(days * 86400)
        copy.legs = legs.map { leg in
            var leg = leg
            leg.stopDates = leg.stopDates.map { $0.addingTimeInterval(delta) }
            return leg
        }
        return copy
    }
}

/// 現在位置を区間線分へ射影する（GPS実位置補正用）。
enum GeoProjection {
    /// 戻り値: 線分上の位置割合（0〜1）と線分からの距離（メートル）
    static func project(latitude: Double, longitude: Double,
                        from: StationCoordinate, to: StationCoordinate)
        -> (fraction: Double, distanceMeters: Double) {
        // 緯度経度をメートル近似へ変換（区間規模では十分）
        let metersPerLat = 111_320.0
        let metersPerLon = 111_320.0 * cos(from.latitude * .pi / 180)
        let ax = 0.0, ay = 0.0
        let bx = (to.longitude - from.longitude) * metersPerLon
        let by = (to.latitude - from.latitude) * metersPerLat
        let px = (longitude - from.longitude) * metersPerLon
        let py = (latitude - from.latitude) * metersPerLat
        let lengthSquared = bx * bx + by * by
        guard lengthSquared > 0 else {
            return (0, hypot(px - ax, py - ay))
        }
        let t = min(1, max(0, (px * bx + py * by) / lengthSquared))
        let closestX = ax + t * bx
        let closestY = ay + t * by
        return (t, hypot(px - closestX, py - closestY))
    }
}

/// 降車駅の出口メモ保存（駅名 → メモ）。
enum ExitNoteStore {
    private static let key = "exitNotes"
    static func all() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    }
    static func note(for station: String) -> String? {
        let value = all()[station]
        return (value?.isEmpty == false) ? value : nil
    }
    static func save(_ notes: [String: String]) {
        UserDefaults.standard.set(notes, forKey: key)
    }
}

/// 定期区間・前回経路の保存。
enum SavedRouteStore {
    static let lastKey = "lastSharedText"
    static let regularKey = "regularSharedText"
    static let regularNameKey = "regularRouteName"
    static func saveLast(_ text: String) {
        UserDefaults.standard.set(text, forKey: lastKey)
    }
}

/// 時刻表を基本に、GPSが取れる区間では現在位置で補正して
/// Live Activityを更新する（NAVITIMEの位置情報連動に相当）。
/// 乗換区間を跨いで表示を切り替え、到着後は5分で自動終了。
@MainActor
final class RouteEngine: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = RouteEngine()

    private var activity: Activity<TransitActivityAttributes>?
    private var route: RouteCandidate?
    private var timer: Timer?
    private var delayTimer: Timer?
    @Published var delayInfo: DelayInfo?
    @Published var isRunning = false
    private let locationManager = CLLocationManager()
    private var lastLocation: CLLocation?
    private var appliedDelayMinutes = 0
    private var reSearchWarning: String?
    private var notifiedReSearchLegs: Set<Int> = []

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 5
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false
    }

    func start(route: RouteCandidate) {
        self.route = route
        appliedDelayMinutes = 0
        reSearchWarning = nil
        notifiedReSearchLegs = []
        isRunning = true
        locationManager.requestAlwaysAuthorization()
        locationManager.startUpdatingLocation()

        let attributes = TransitActivityAttributes(
            routeURL: route.routeURL,
            finalStation: route.legs.last?.alightStation ?? "")
        activity = try? Activity.request(
            attributes: attributes,
            content: ActivityContent(state: currentState(), staleDate: Date().addingTimeInterval(30)),
            pushType: nil // 無料Apple IDではプッシュ通知が使えないため端末内更新のみ
        )
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // 遅延チェックは別系統: 5分ごとに運行情報を確認する
        delayTimer?.invalidate()
        delayTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkDelay() }
        }
        Task { await checkDelay() }
        scheduleVibrationAlerts(route: route)
    }

    /// 乗換駅・目的駅の到着2分前に、音なし・バイブのみの通知を予約する。
    private func scheduleVibrationAlerts(route: RouteCandidate) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { _, _ in }
        center.removePendingNotificationRequests(withIdentifiers: (0..<10).map { "vibe-\($0)" })
        for (index, leg) in route.legs.enumerated() {
            let fireDate = leg.arriveDate.addingTimeInterval(-120)
            let interval = fireDate.timeIntervalSinceNow
            guard interval > 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = "まもなく\(leg.alightStation)駅"
            content.body = index + 1 < route.legs.count ? "乗り換え駅に到着します" : "目的駅に到着します"
            content.sound = nil // 音なし。バイブのみ（端末のバイブ設定に従う）
            content.interruptionLevel = .timeSensitive
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            center.add(UNNotificationRequest(identifier: "vibe-\(index)", content: content, trigger: trigger))
        }
    }

    func stop() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: (0..<10).map { "vibe-\($0)" })
        timer?.invalidate()
        delayTimer?.invalidate()
        locationManager.stopUpdatingLocation()
        isRunning = false
        Task {
            await activity?.end(nil, dismissalPolicy: .immediate)
            activity = nil
        }
    }

    /// 遅延チェック（別系統）。遅延分だけ今後の停車時刻をずらす。
    /// 同じ遅延を二重に足さないよう、適用済み分との差だけ動かす。
    func checkDelay() async {
        guard let route, let leg = currentLeg() else { return }
        let lineName = leg.lineLabel.components(separatedBy: " ").first ?? leg.lineLabel
        guard let info = await DelayService.check(lineName: lineName) else { return }
        delayInfo = info
        let minutes = info.isDelayed ? (info.estimatedDelayMinutes ?? 0) : 0
        let diff = minutes - appliedDelayMinutes
        if diff != 0 {
            appliedDelayMinutes = minutes
            let now = Date()
            // 遅れは現在区間だけに適用する。乗り換え先の発車時刻は動かさない
            // （余裕がどれだけ減ったかを表示・警告するため）
            let legIndex = currentLegIndex(now: now)
            if var updated = self.route, updated.legs.indices.contains(legIndex) {
                updated.legs[legIndex].stopDates = updated.legs[legIndex].stopDates.map {
                    $0 > now ? $0.addingTimeInterval(TimeInterval(diff * 60)) : $0
                }
                self.route = updated
            }
            checkTransferMargin()
            tick()
        }
    }

    /// 遅延で乗り換え余裕が2分未満になったら音なし通知＋再検索を促す。
    private func checkTransferMargin() {
        guard let route else { return }
        let now = Date()
        for index in 0..<(route.legs.count - 1) {
            let margin = route.legs[index + 1].departDate
                .timeIntervalSince(route.legs[index].arriveDate)
            guard route.legs[index].arriveDate > now, margin < 120 else { continue }
            reSearchWarning = "乗り換えの余裕が少なくなりました。タップして再検索してください"
            guard !notifiedReSearchLegs.contains(index) else { continue }
            notifiedReSearchLegs.insert(index)
            let content = UNMutableNotificationContent()
            content.title = "乗り換えに注意"
            content.body = "\(route.legs[index].alightStation)駅での乗り換え余裕が2分未満です。再検索を検討してください"
            content.sound = nil
            content.interruptionLevel = .timeSensitive
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "research-\(index)",
                                      content: content, trigger: nil))
        }
    }

    /// 深夜帯（到着23時以降または4時前）かどうか。終電とは断定しない。
    nonisolated static func isLateNight(arrival: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        let hour = calendar.component(.hour, from: arrival)
        return hour >= 23 || hour < 4
    }

    private func currentLegIndex(now: Date = Date()) -> Int {
        guard let route else { return 0 }
        for (index, leg) in route.legs.enumerated() where now < leg.arriveDate {
            return index
        }
        return max(0, route.legs.count - 1)
    }

    /// 駅間の現在位置を時刻で補間する（0=出発駅、1=降車駅）。
    private func progressFraction(leg: RouteLeg, now: Date) -> Double {
        let dates = leg.stopDates
        guard dates.count > 1 else { return 0 }
        if now <= dates[0] { return 0 }
        if now >= dates[dates.count - 1] { return 1 }
        for i in 1..<dates.count where now < dates[i] {
            let span = dates[i].timeIntervalSince(dates[i - 1])
            let frac = span > 0 ? now.timeIntervalSince(dates[i - 1]) / span : 0
            return (Double(i - 1) + frac) / Double(dates.count - 1)
        }
        return 1
    }

    private func currentLeg() -> RouteLeg? {
        route?.legs[safe: currentLegIndex()]
    }

    private func tick() {
        guard let activity else { return }
        let state = currentState()
        Task {
            await activity.update(
                ActivityContent(state: state, staleDate: Date().addingTimeInterval(30)))
        }
        if state.phase == "arrived" {
            timer?.invalidate()
            delayTimer?.invalidate()
            locationManager.stopUpdatingLocation()
            isRunning = false
            Task {
                try? await Task.sleep(for: .seconds(300))
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func currentState() -> TransitActivityAttributes.ContentState {
        let now = Date()
        guard let route, let leg = currentLeg() else {
            return .init(phase: "arrived", trainType: "", lineLabel: "",
                         stations: [], nextIndex: 0, remainingStops: 0,
                         alightStation: "", departureDate: now, arrivalDate: now,
                         platform: nil, transferLine: nil, transferPlatform: nil,
                         transferDepartDate: nil, gpsActive: false, delayText: nil)
        }
        let legIndex = currentLegIndex(now: now)
        let nextLeg = route.legs[safe: legIndex + 1]
        let arrived = now >= (route.legs.last?.arriveDate ?? now)
        let beforeBoarding = now < leg.departDate
        // 次駅: 時刻表で未来の最初の停車駅
        var nextIndex = leg.stopDates.firstIndex(where: { $0 > now }) ?? leg.stations.count - 1
        if beforeBoarding { nextIndex = min(1, leg.stations.count - 1) }
        let isTransferNext = nextLeg != nil && nextIndex == leg.stations.count - 1 && !beforeBoarding
        let phase = arrived ? "arrived"
            : beforeBoarding ? (legIndex == 0 ? "beforeBoarding" : "transfer")
            : "riding"
        // GPS実位置補正: 線分から3km以内なら射影位置、離れていれば時刻表基準
        var progress = progressFraction(leg: leg, now: now)
        var gpsNote: String?
        var gpsOnRoute = false
        if phase == "riding" {
            if let location = lastLocation,
               now.timeIntervalSince(location.timestamp) < 90,
               location.horizontalAccuracy >= 0, location.horizontalAccuracy < 500,
               let from = leg.fromCoordinate, let to = leg.toCoordinate {
                let projected = GeoProjection.project(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude, from: from, to: to)
                if projected.distanceMeters <= 3000 {
                    progress = projected.fraction
                    gpsOnRoute = true
                } else {
                    gpsNote = "現在地が経路から離れているため時刻表で表示中"
                }
            } else if leg.fromCoordinate != nil {
                gpsNote = "GPSを取得できないため時刻表で表示中"
            }
        }
        let secondsToAlight = leg.arriveDate.timeIntervalSince(now)
        let showTransferGuide = nextLeg != nil && !beforeBoarding
            && secondsToAlight <= 120 && secondsToAlight > -60
        let finalStation = route.legs.last?.alightStation ?? ""
        let exitNote = (nextLeg == nil && secondsToAlight <= 600)
            ? ExitNoteStore.note(for: finalStation) : nil
        return .init(
            phase: phase,
            trainType: leg.trainType,
            lineLabel: leg.lineLabel,
            stations: leg.stations,
            nextIndex: nextIndex,
            remainingStops: max(0, leg.stations.count - nextIndex),
            alightStation: leg.alightStation,
            departureDate: leg.departDate,
            arrivalDate: leg.arriveDate,
            platform: leg.platform,
            transferLine: (isTransferNext || showTransferGuide) ? nextLeg?.lineLabel : nil,
            transferPlatform: (isTransferNext || showTransferGuide) ? nextLeg?.platform : nil,
            transferDepartDate: (isTransferNext || showTransferGuide) ? nextLeg?.departDate : nil,
            gpsActive: gpsOnRoute,
            delayText: reSearchWarning
                ?? (delayInfo?.isDelayed == true ? delayInfo?.message : nil),
            progress: progress,
            gpsNote: gpsNote,
            showTransferGuide: showTransferGuide,
            exitNote: exitNote,
            isLateNight: Self.isLateNight(arrival: route.legs.last?.arriveDate ?? now))
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.lastLocation = location
            self.tick()
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// アプリ内検索（将来用）。公式APIがないため現状は共有経由が正。
enum YahooRouteService {
    static func search(from: String, to: String) async -> [RouteCandidate] { [] }
}
