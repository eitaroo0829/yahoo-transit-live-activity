import ActivityKit
import SwiftUI
import WidgetKit

/// NAVITIMEの停車駅案内の見た目を再現する表示。
/// ロック画面: 白地、種別バッジ、路線・行き先、次は◯◯、駅名を縦に並べた路線図。
/// Dynamic Island小: あと◯駅。長押し拡大: 降車駅・到着時刻・路線図。
struct TransitLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TransitActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(.white)
                .activitySystemActionForegroundColor(.black)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    ExpandedView(context: context)
                }
            } compactLeading: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(.green)
            } compactTrailing: {
                HStack(spacing: 2) {
                    Text("あと").font(.caption2)
                    Text(context.state.arrivalDate, style: .timer)
                        .font(.caption.bold())
                        .monospacedDigit()
                }
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(.green)
            }
            .widgetURL(URL(string: context.attributes.routeURL))
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<TransitActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if !context.state.trainType.isEmpty {
                Text(context.state.trainType)
                    .font(.caption.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black, in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(.white)
                }
                Text(context.state.lineLabel)
                    .font(.subheadline.bold())
                Spacer()
                if context.state.gpsActive {
                    Text("GPS")
                        .font(.caption2.bold())
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(.green)
                }
            }
            if context.state.phase == "arrived" {
                Text("\(context.attributes.finalStation)駅に到着しました")
                    .font(.title3.bold())
                if let exitNote = context.state.exitNote {
                    Text("出口：\(exitNote)").font(.headline.bold())
                }
            } else if context.state.phase == "beforeBoarding" || context.state.phase == "transfer" {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(context.state.stations.first ?? "")駅 \(context.state.platform.map { $0 + "番線" } ?? "")")
                        .font(.title3.bold())
                    HStack(spacing: 4) {
                        Text(context.state.departureDate, style: .time)
                        Text("発車まであと")
                        Text(context.state.departureDate, style: .timer)
                    }
                    .font(.subheadline)
                }
                StationDiagram(
                    stations: context.state.stations,
                    nextIndex: context.state.nextIndex,
                    alightStation: context.state.alightStation,
                    progress: context.state.progress
                )
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("次は").font(.subheadline)
                    Text(nextStation).font(.title2.bold())
                    Spacer()
                    Text("あと").font(.subheadline)
                    Text(context.state.arrivalDate, style: .timer)
                        .font(.title3.bold())
                        .monospacedDigit()
                }
                StationDiagram(
                    stations: context.state.stations,
                    nextIndex: context.state.nextIndex,
                    alightStation: context.state.alightStation,
                    progress: context.state.progress
                )
                if context.state.showTransferGuide {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(context.state.alightStation)で乗り換え\(context.state.transferPlatform.map { " \($0)番線" } ?? "")")
                            .font(.title3.bold())
                        if let depart = context.state.transferDepartDate {
                            HStack(spacing: 4) {
                                Text("発車まであと")
                                Text(depart, style: .timer).monospacedDigit()
                            }
                            .font(.headline.bold())
                        }
                        if let line = context.state.transferLine {
                            Text(line).font(.caption.bold())
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                }
                if let exitNote = context.state.exitNote {
                    Text("出口：\(exitNote)").font(.headline.bold())
                }
                if let delay = context.state.delayText {
                    Text(delay).font(.caption.bold()).foregroundStyle(.red)
                }
                if context.state.isLateNight {
                    Text("深夜帯の経路です（終電かどうかは未確認）")
                        .font(.caption.bold()).foregroundStyle(.orange)
                }
                if let gpsNote = context.state.gpsNote {
                    Text(gpsNote).font(.caption2).foregroundStyle(.gray)
                }
            }
        }
        .padding(14)
        .foregroundStyle(.black)
    }

    private var nextStation: String {
        let stations = context.state.stations
        guard stations.indices.contains(context.state.nextIndex) else {
            return context.state.alightStation
        }
        return stations[context.state.nextIndex]
    }
}

private struct ExpandedView: View {
    let context: ActivityViewContext<TransitActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "tram.fill").foregroundStyle(.green)
                Text("\(context.state.alightStation)駅で降車")
                    .font(.subheadline.bold())
                Spacer()
                if context.state.gpsActive {
                    Text("GPS").font(.caption2.bold()).foregroundStyle(.green)
                }
            }
            HStack(spacing: 4) {
                Text("次は").font(.caption)
                Text(nextStationName).font(.subheadline.bold())
                Spacer()
                Text("あと").font(.caption)
                Text(context.state.arrivalDate, style: .timer)
                    .font(.subheadline.bold())
                    .monospacedDigit()
            }
            StationDiagram(
                stations: context.state.stations,
                nextIndex: context.state.nextIndex,
                alightStation: context.state.alightStation,
                progress: context.state.progress
            )
        }
        .padding(.horizontal, 8)
    }

    private var nextStationName: String {
        let stations = context.state.stations
        guard stations.indices.contains(context.state.nextIndex) else {
            return context.state.alightStation
        }
        return stations[context.state.nextIndex]
    }
}

/// 駅名を縦書きで並べ、路線の線・停車駅の丸・現在位置の矢印を描く。
private struct StationDiagram: View {
    let stations: [String]
    let nextIndex: Int
    let alightStation: String
    var progress: Double = 0

    var body: some View {
        GeometryReader { geo in
            let count = max(stations.count, 1)
            let step = geo.size.width / CGFloat(count)
            ZStack(alignment: .topLeading) {
                // 路線の線（過ぎた区間は灰色、残りは緑）
                Capsule().fill(.gray.opacity(0.35))
                    .frame(height: 8)
                    .offset(y: 52)
                Capsule().fill(.green)
                    .frame(width: geo.size.width * CGFloat(count - nextIndex) / CGFloat(count), height: 8)
                    .offset(x: step * CGFloat(nextIndex) - step / 2, y: 52)
                ForEach(Array(stations.enumerated()), id: \.offset) { index, name in
                    VStack(spacing: 2) {
                        Text(name.map(String.init).joined(separator: "\n"))
                            .font(.system(size: 10, weight: (name == alightStation || index == nextIndex) ? .heavy : .regular))
                            .foregroundStyle(name == alightStation ? .green : .black)
                            .multilineTextAlignment(.center)
                            .frame(height: 48, alignment: .bottom)
                        Circle()
                            .fill(.white)
                            .stroke(.gray, lineWidth: 1)
                            .frame(width: 7, height: 7)
                    }
                    .frame(width: step)
                    .offset(x: step * CGFloat(index))
                }
                // 現在位置の矢印（次の駅の手前）
                Image(systemName: "arrowtriangle.right.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .offset(x: geo.size.width * CGFloat(progress) - 6, y: 50)
            }
        }
        .frame(height: 68)
    }
}
