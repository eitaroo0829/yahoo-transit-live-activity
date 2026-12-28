import ActivityKit
import Foundation

/// NAVITIMEの停車駅案内と同じ表示項目を持つLive Activity。
/// 乗換で区間が変わるため、表示項目はすべて動的状態に入れる。
struct TransitActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// beforeBoarding / riding / transfer / arrived
        var phase: String
        var trainType: String        // 例: 特急（各駅停車は空）
        var lineLabel: String        // 例: 東急東横線 森林公園行
        var stations: [String]       // 現在区間の停車駅の並び
        var nextIndex: Int           // stationsの中で「次は」の駅の位置
        var remainingStops: Int      // 乗換・降車まであと何駅か
        var alightStation: String    // 現在区間の降車駅
        var departureDate: Date      // 現在区間の発車時刻
        var arrivalDate: Date        // 現在区間の到着時刻
        var platform: String?        // 乗車番線
        var transferLine: String?    // 乗換先の路線・行き先
        var transferPlatform: String?
        var transferDepartDate: Date?
        var gpsActive: Bool          // GPS補正中（NAVITIMEのGPSバッジ相当）
        var delayText: String?       // 遅延情報（別系統チェックの結果）
        var progress: Double = 0     // 区間内の現在位置（0〜1、駅間を補間）
        var gpsNote: String? = nil   // GPS補正できない理由（時刻表表示中など）
        var showTransferGuide: Bool = false // 降車2分前〜降車まで乗り換え案内を強調
        var exitNote: String? = nil  // 目的駅の出口メモ（登録済みの場合）
        var isLateNight: Bool = false // 深夜帯の経路（終電とは断定しない）
    }

    var routeURL: String         // Yahoo!乗換案内のルートURL（タップで開く）
    var finalStation: String     // 最終到着駅
}
