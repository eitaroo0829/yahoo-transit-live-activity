import SwiftUI

/// ロック画面（白地）とDynamic Island拡大（黒地）で色を分けるための配色。
/// 既定色はダークモードで白文字になり白地で見えなくなるため、
/// 全テキスト色を明示的に指定する。
struct TransitPalette {
    let text: Color          // 基本文字色
    let subText: Color       // 補足文字色
    let alight: Color        // 降車・乗り換え駅（緑）
    static let light = TransitPalette(text: .black, subText: .black, alight: .green)
    static let dark = TransitPalette(text: .white, subText: .white, alight: .green)
}

extension TransitActivityAttributes.ContentState {
    var nextStationName: String {
        stations.indices.contains(nextIndex) ? stations[nextIndex] : alightStation
    }
}

/// ロック画面表示の中身。ウィジェットとアプリ内プレビューで共用する。
struct LockScreenContentView: View {
    let state: TransitActivityAttributes.ContentState
    let finalStation: String
    var palette: TransitPalette = .light

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if !state.trainType.isEmpty {
                    Text(state.trainType)
                        .font(.caption.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(Color.white)
                }
                Text(state.lineLabel)
                    .font(.subheadline.bold())
                    .foregroundStyle(palette.text)
                Spacer()
                if state.gpsActive {
                    Text("GPS")
                        .font(.caption2.bold())
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.green)
                }
            }
            if state.phase == "arrived" {
                Text("\(finalStation)駅に到着しました")
                    .font(.title3.bold())
                    .foregroundStyle(palette.text)
                if let exitNote = state.exitNote {
                    Text("出口：\(exitNote)").font(.headline.bold())
                        .foregroundStyle(palette.text)
                }
            } else if state.phase == "beforeBoarding" || state.phase == "transfer" {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(state.stations.first ?? "")駅 \(state.platform.map { $0 + "番線" } ?? "")")
                        .font(.title3.bold())
                        .foregroundStyle(palette.text)
                    HStack(spacing: 4) {
                        Text(state.departureDate, style: .time)
                        Text("発車まであと")
                        Text(state.departureDate, style: .timer)
                    }
                    .font(.subheadline.bold())
                    .foregroundStyle(palette.text)
                }
                StationDiagram(stations: state.stations, nextIndex: state.nextIndex,
                               alightStation: state.alightStation, progress: state.progress,
                               palette: palette)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("次は").font(.subheadline.bold())
                        .foregroundStyle(palette.text)
                    Text(state.nextStationName).font(.title2.heavy)
                        .foregroundStyle(palette.text)
                    Spacer()
                    Text("あと").font(.subheadline.bold())
                        .foregroundStyle(palette.text)
                    Text(state.arrivalDate, style: .timer)
                        .font(.title3.heavy)
                        .monospacedDigit()
                        .foregroundStyle(palette.text)
                }
                StationDiagram(stations: state.stations, nextIndex: state.nextIndex,
                               alightStation: state.alightStation, progress: state.progress,
                               palette: palette)
                if state.showTransferGuide {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(state.alightStation)で乗り換え\(state.transferPlatform.map { " \($0)番線" } ?? "")")
                            .font(.title3.bold())
                            .foregroundStyle(palette.text)
                        if let depart = state.transferDepartDate {
                            HStack(spacing: 4) {
                                Text("発車まであと")
                                Text(depart, style: .timer).monospacedDigit()
                            }
                            .font(.headline.bold())
                            .foregroundStyle(palette.text)
                        }
                        if let line = state.transferLine {
                            Text(line).font(.caption.bold())
                                .foregroundStyle(palette.text)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                }
                if let exitNote = state.exitNote {
                    Text("出口：\(exitNote)").font(.headline.bold())
                        .foregroundStyle(palette.text)
                }
                if let delay = state.delayText {
                    Text(delay).font(.caption.bold()).foregroundStyle(Color.red)
                }
                if state.isLateNight {
                    Text("深夜帯の経路です（終電かどうかは未確認）")
                        .font(.caption.bold()).foregroundStyle(Color.orange)
                }
                if let gpsNote = state.gpsNote {
                    Text(gpsNote).font(.caption2.bold()).foregroundStyle(palette.subText)
                }
            }
        }
        .padding(14)
    }
}

/// Dynamic Island拡大表示の中身（黒地・白文字）。
struct ExpandedContentView: View {
    let state: TransitActivityAttributes.ContentState
    var palette: TransitPalette = .dark

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "tram.fill").foregroundStyle(Color.green)
                Text("\(state.alightStation)駅で降車")
                    .font(.subheadline.bold())
                    .foregroundStyle(palette.text)
                Spacer()
                if state.gpsActive {
                    Text("GPS").font(.caption2.bold()).foregroundStyle(Color.green)
                }
            }
            HStack(spacing: 4) {
                Text("次は").font(.caption.bold()).foregroundStyle(palette.text)
                Text(state.nextStationName).font(.subheadline.heavy)
                    .foregroundStyle(palette.text)
                Spacer()
                Text("あと").font(.caption.bold()).foregroundStyle(palette.text)
                Text(state.arrivalDate, style: .timer)
                    .font(.subheadline.heavy)
                    .monospacedDigit()
                    .foregroundStyle(palette.text)
            }
            StationDiagram(stations: state.stations, nextIndex: state.nextIndex,
                           alightStation: state.alightStation, progress: state.progress,
                           palette: palette)
        }
        .padding(.horizontal, 8)
    }
}

/// 駅名を縦書きで並べ、路線の線・停車駅の丸・現在位置の矢印を描く。
/// 駅名は全て palette.text（ロック画面では黒）、次駅は太字、降車駅は緑。
struct StationDiagram: View {
    let stations: [String]
    let nextIndex: Int
    let alightStation: String
    var progress: Double = 0
    var palette: TransitPalette = .light

    var body: some View {
        GeometryReader { geo in
            let count = max(stations.count, 1)
            let step = geo.size.width / CGFloat(count)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color.gray.opacity(0.35))
                    .frame(height: 8)
                    .offset(y: 52)
                Capsule().fill(Color.green)
                    .frame(width: geo.size.width * CGFloat(count - nextIndex) / CGFloat(count), height: 8)
                    .offset(x: step * CGFloat(nextIndex) - step / 2, y: 52)
                ForEach(Array(stations.enumerated()), id: \.offset) { index, name in
                    VStack(spacing: 2) {
                        Text(name.map(String.init).joined(separator: "\n"))
                            .font(.system(size: 10, weight: (name == alightStation || index == nextIndex) ? .heavy : .semibold))
                            .foregroundStyle(name == alightStation ? palette.alight : palette.text)
                            .multilineTextAlignment(.center)
                            .frame(height: 48, alignment: .bottom)
                        Circle()
                            .fill(Color.white)
                            .stroke(Color.gray, lineWidth: 1)
                            .frame(width: 7, height: 7)
                    }
                    .frame(width: step)
                    .offset(x: step * CGFloat(index))
                }
                Image(systemName: "arrowtriangle.right.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.red)
                    .offset(x: geo.size.width * CGFloat(progress) - 6, y: 50)
            }
        }
        .frame(height: 68)
    }
}
