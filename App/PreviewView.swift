import SwiftUI

/// 全フェーズ・全パターンの表示を並べて確認する視覚テスト画面。
/// 起動引数 -preview で直接開く（CIのスクリーンショット用）。
struct PreviewView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                sample("乗車前", state: Self.state(phase: "beforeBoarding", nextIndex: 1, progress: 0))
                sample("乗車中（駅数多）", state: Self.state(phase: "riding", nextIndex: 1, progress: 0.06))
                sample("乗車中（駅数少）", state: Self.state(phase: "riding", stations: ["日吉", "武蔵小杉"], nextIndex: 1, progress: 0.5, alight: "武蔵小杉"))
                sample("乗り換え直前", state: Self.state(phase: "riding", nextIndex: 15, progress: 0.93, transfer: true))
                sample("遅延・深夜・GPS注記", state: Self.state(phase: "riding", nextIndex: 3, progress: 0.2, delay: true, lateNight: true, gpsNote: true))
                sample("到着", state: Self.state(phase: "arrived", nextIndex: 15, progress: 1, exit: true))
                Text("Dynamic Island拡大（黒地）").font(.headline)
                ExpandedContentView(state: Self.state(phase: "riding", nextIndex: 1, progress: 0.06), palette: .dark)
                    .padding(.vertical, 10)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 24))
            }
            .padding()
        }
        .background(Color.gray.opacity(0.3))
    }

    private func sample(_ title: String, state: TransitActivityAttributes.ContentState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            LockScreenContentView(state: state, finalStation: "九段下", palette: .light)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 24))
        }
    }

    private static func state(phase: String, stations: [String]? = nil, nextIndex: Int,
                              progress: Double, alight: String = "九段下",
                              transfer: Bool = false, delay: Bool = false,
                              lateNight: Bool = false, gpsNote: Bool = false,
                              exit: Bool = false) -> TransitActivityAttributes.ContentState {
        let many = ["本八幡", "篠崎", "瑞江", "一之江", "船堀", "東大島", "大島", "西大島",
                    "住吉", "菊川", "森下", "浜町", "馬喰横山", "岩本町", "神保町", "九段下"]
        return .init(
            phase: phase, trainType: "", lineLabel: "都営新宿線 笹塚行",
            stations: stations ?? many, nextIndex: nextIndex,
            remainingStops: max(0, (stations ?? many).count - nextIndex),
            alightStation: alight,
            departureDate: Date().addingTimeInterval(300),
            arrivalDate: Date().addingTimeInterval(1500),
            platform: "2",
            transferLine: transfer ? "都営三田線 日吉行" : nil,
            transferPlatform: transfer ? "1" : nil,
            transferDepartDate: transfer ? Date().addingTimeInterval(420) : nil,
            gpsActive: !gpsNote,
            delayText: delay ? "都営新宿線は遅延しています。タップして再検索してください" : nil,
            progress: progress,
            gpsNote: gpsNote ? "現在地が経路から離れているため時刻表で表示中" : nil,
            showTransferGuide: transfer,
            exitNote: exit ? "3番出口" : nil,
            isLateNight: lateNight)
    }
}
