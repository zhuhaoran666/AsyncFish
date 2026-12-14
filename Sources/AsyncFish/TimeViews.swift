import SwiftUI

private let mint = Color(red: 0.45, green: 0.97, blue: 0.78)
private let apricot = Color(red: 1.0, green: 0.73, blue: 0.48)

struct TimeCard: View {
    let title: String
    let times: Durations
    let running: Bool

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle().fill(running ? mint : Color.white.opacity(0.55)).frame(width: 7, height: 7)
                        Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    Text(Durations.time(times.total))
                        .font(.system(size: 31, weight: .semibold, design: .rounded))
                        .monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                        .accessibilityLabel("总时长 " + Durations.time(times.total))
                }
                Spacer()
                ZStack {
                    Circle().stroke(.white.opacity(0.13), lineWidth: 4)
                    Circle().trim(from: 0, to: times.ratio)
                        .stroke(mint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Image(systemName: "fish.fill").font(.system(size: 15))
                        Text(times.ratio, format: .percent.precision(.fractionLength(0)))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                    }.foregroundStyle(mint)
                }
                .frame(width: 53, height: 53)
                .accessibilityLabel("摸鱼占比")
                .accessibilityValue(times.ratio.formatted(.percent.precision(.fractionLength(0))))
            }
            Divider().overlay(Color.white.opacity(0.15))
            HStack {
                metric("摸鱼", symbol: "fish.fill", value: times.fishing, color: mint)
                Spacer()
                metric("工作", symbol: "briefcase.fill", value: times.working, color: apricot)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(LinearGradient(colors: [Color(red: 0.12, green: 0.22, blue: 0.34),
                                           Color(red: 0.05, green: 0.11, blue: 0.2)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func metric(_ label: String, symbol: String, value: TimeInterval, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(color)
            Text(label).font(.system(size: 12)).foregroundStyle(color)
            Text(Durations.time(value)).font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }
    }
}

struct MenuClock: View {
    let clock: WorkClock

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let latest = clock.current(at: context.date) ?? clock.history.first { $0.project == clock.project }
            let label = clock.running ? "上班中" : (latest == nil ? "未上班" : "上次记录")
            TimeCard(title: "\(label) · \(clock.project)", times: latest?.times ?? Durations(), running: clock.running)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .frame(width: 342)
    }
}

struct HistoryView: View {
    let clock: WorkClock
    var controls: WorkMenu?
    @State private var project: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let controls {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Menu {
                            ForEach(clock.projects, id: \.self) { name in
                                Button(name) { clock.selectProject(name); controls.refresh() }
                            }
                            Divider()
                            Button("新建项目…") { controls.newProject() }
                        } label: {
                            Label(clock.project, systemImage: "folder").lineLimit(1)
                        }.fixedSize().frame(maxWidth: 210, alignment: .leading).clipped()
                            .disabled(clock.running || clock.readFailed)
                        Text(controls.status).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(controls.previewTitle) { controls.onPreview?() }
                    Button(clock.running ? "愉快下班" : "开始上班") {
                        project = nil
                        controls.toggleShift()
                    }.buttonStyle(.borderedProminent).disabled(clock.readFailed)
                }.controlSize(.large)
                Divider()
            }
            HStack {
                Text("工时统计").font(.title2.bold())
                Spacer()
                Picker("选择项目", selection: $project) {
                    Text("全部项目").tag(String?.none)
                    ForEach(clock.projects, id: \.self) { name in Text(name).tag(Optional(name)) }
                }.labelsHidden().frame(width: 200)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let current = clock.current(at: context.date)
                let shifts = ([current].compactMap { $0 } + clock.history).filter { project == nil || $0.project == project }
                let total = shifts.reduce(Durations()) { $0 + $1.times }
                VStack(spacing: 12) {
                    TimeCard(title: "累计时长 · \(shifts.count) 次上班", times: total, running: shifts.first.map { $0.end == nil } ?? false)
                    if shifts.isEmpty {
                        ContentUnavailableView("暂无记录", systemImage: "clock",
                            description: Text("点击「开始上班」开始计时，或用「试开抖音 10 秒」检查窗口。"))
                    } else {
                        HStack {
                            Text("项目 / 起止时间")
                            Spacer()
                            ForEach(["总时长", "摸鱼", "工作"], id: \.self) { title in
                                Text(title).frame(width: 84, alignment: .trailing)
                            }
                        }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(shifts) { shift in
                                    Divider()
                                    shiftRow(shift)
                                }
                            }
                        }
                    }
                }
            }
            Text("摸鱼按抖音窗口打开时长计算，工作按所有 Agent 停止的时长计算。两项独立计时。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(minWidth: 590, minHeight: 480)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func shiftRow(_ shift: Shift) -> some View {
        let start = shift.start.formatted(date: .numeric, time: .shortened)
        let end = shift.end.map {
            $0.formatted(date: Calendar.current.isDate(shift.start, inSameDayAs: $0) ? .omitted : .numeric,
                         time: .shortened)
        } ?? "进行中"
        return HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(shift.project).font(.body.weight(.medium)).lineLimit(1)
                Text("\(start) – \(end)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Durations.time(shift.times.total)).frame(width: 84, alignment: .trailing)
            Text(Durations.time(shift.times.fishing)).frame(width: 84, alignment: .trailing)
            Text(Durations.time(shift.times.working)).frame(width: 84, alignment: .trailing)
        }.monospacedDigit().padding(.horizontal, 8).padding(.vertical, 11)
    }
}
