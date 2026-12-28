import ActivityKit
import Foundation

/// NAVITIMEの停車駅案内と同じ表示項目を持つLive Activity。
/// 静的属性はルート全体、動的状態は現在位置まわり。
struct TransitActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// beforeBoarding / riding / transfer / arrived
        var phase: String
        /// stations の中で「次は」の駅の位置
        var nextIndex: Int
        /// 乗換・降車まであと何駅か
        var remainingStops: Int
        /// 到着予定時刻（カウントダウン表示用）
        var arrivalDate: Date
        /// 乗換情報（乗換フェーズのみ）
        var transferLine: String?
        var transferPlatform: String?
        var transferDepartDate: Date?
        /// GPSで位置を補正できているか（NAVITIMEのGPSバッジ相当）
        var gpsActive: Bool
    }

    var trainType: String        // 例: 各駅停車
    var lineLabel: String        // 例: 東急東横線 渋谷行
    var stations: [String]       // 停車駅の並び（路線図表示用）
    var alightStation: String    // 降車駅
    var routeURL: String         // Yahoo!路線情報のルートURL（タップで開く）
}
