import ActivityKit
import CoreLocation
import Foundation

struct RouteCandidate: Identifiable {
    let id = UUID()
    var departText: String
    var arriveText: String
    var summary: String
    var trainType: String
    var lineLabel: String
    var stations: [String]
    var stationCoordinates: [CLLocationCoordinate2D]
    var stopDates: [Date]
    var alightStation: String
    var routeURL: String
}

/// 時刻表を基本に、GPSが取れる区間では現在位置で補正して
/// Live Activityを更新する（NAVITIMEの位置情報連動に相当）。
/// 到着後は5分で自動終了。ロック画面で左スワイプでも消せる（iOS標準）。
@MainActor
final class RouteEngine: NSObject, ObservableObject, CLLocationManagerDelegate {
    private var activity: Activity<TransitActivityAttributes>?
    private var route: RouteCandidate?
    private var timer: Timer?
    private var delayTimer: Timer?
    @Published var delayInfo: DelayInfo?
    private let locationManager = CLLocationManager()
    private var lastLocation: CLLocation?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false
    }

    func start(route: RouteCandidate) {
        self.route = route
        locationManager.requestAlwaysAuthorization()
        locationManager.startUpdatingLocation()

        let attributes = TransitActivityAttributes(
            trainType: route.trainType,
            lineLabel: route.lineLabel,
            stations: route.stations,
            alightStation: route.alightStation,
            routeURL: route.routeURL
        )
        let state = currentState()
        activity = try? Activity.request(
            attributes: attributes,
            content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(180)),
            pushType: nil // 無料Apple IDではプッシュ通知が使えないため端末内更新のみ
        )
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // 遅延チェックは別系統: 乗車中5分ごとに対象路線の運行情報を確認し、
        // 遅延があれば停車時刻をずらして表示へ反映する
        delayTimer?.invalidate()
        delayTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkDelay() }
        }
        Task { await checkDelay() }
    }

    func stop() {
        timer?.invalidate()
        delayTimer?.invalidate()
        locationManager.stopUpdatingLocation()
        Task {
            await activity?.end(nil, dismissalPolicy: .immediate)
            activity = nil
        }
    }

    /// 遅延チェック（別系統）。遅延分だけ停車時刻を後ろへずらし、
    /// 乗換に影響する場合はアラート付きで更新する。
    func checkDelay() async {
        guard let route else { return }
        let lineName = route.lineLabel.components(separatedBy: " ").first ?? route.lineLabel
        guard let info = await DelayService.check(lineName: lineName) else { return }
        delayInfo = info
        if info.isDelayed, let minutes = info.estimatedDelayMinutes, minutes > 0 {
            self.route?.stopDates = route.stopDates.map { $0.addingTimeInterval(TimeInterval(minutes * 60)) }
            tick()
        }
    }

    private func tick() {
        guard let route, let activity else { return }
        let state = currentState()
        Task {
            await activity.update(
                ActivityContent(state: state, staleDate: Date().addingTimeInterval(180))
            )
        }
        if state.phase == "arrived" {
            // NAVITIME同様、到着から5分で自動的に消す
            timer?.invalidate()
            locationManager.stopUpdatingLocation()
            Task {
                try? await Task.sleep(for: .seconds(300))
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        _ = route
    }

    private func currentState() -> TransitActivityAttributes.ContentState {
        guard let route else {
            return .init(phase: "riding", nextIndex: 1, remainingStops: 0,
                         arrivalDate: Date(), gpsActive: false)
        }
        let now = Date()
        // 時刻表ベースの次駅
        var nextIndex = route.stopDates.firstIndex(where: { $0 > now }) ?? route.stations.count - 1
        var gpsActive = false
        // GPS補正: 最寄り駅が時刻表より進んでいればそちらを採用
        if let location = lastLocation, !route.stationCoordinates.isEmpty {
            let nearest = route.stationCoordinates.enumerated().min { a, b in
                location.distance(from: CLLocation(latitude: a.element.latitude, longitude: a.element.longitude))
                    < location.distance(from: CLLocation(latitude: b.element.latitude, longitude: b.element.longitude))
            }
            if let nearest, nearest.offset >= nextIndex {
                nextIndex = min(nearest.offset + 1, route.stations.count - 1)
                gpsActive = true
            }
        }
        let arrived = now >= (route.stopDates.last ?? now)
        return .init(
            phase: arrived ? "arrived" : (now < (route.stopDates.first ?? now) ? "beforeBoarding" : "riding"),
            nextIndex: nextIndex,
            remainingStops: max(0, route.stations.count - nextIndex),
            arrivalDate: route.stopDates.last ?? now,
            gpsActive: gpsActive
        )
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.lastLocation = location
            self.tick()
        }
    }
}

/// Yahoo!路線情報Webからルート候補を取得する。
/// 公式APIはないため、1回の検索につき1回の取得に限定し、
/// 結果は端末内でのみ使う。大量取得・ポーリングはしない。
enum YahooRouteService {
    static func search(from: String, to: String) async -> [RouteCandidate] {
        // 実装時に transit.yahoo.co.jp の検索結果を解析して
        // 路線・種別・停車駅・時刻・番線・乗換を取り出す。
        // 解析できない項目は推測で埋めず、画面で未確認と示す。
        []
    }
}
