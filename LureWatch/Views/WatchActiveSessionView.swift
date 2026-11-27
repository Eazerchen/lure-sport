import SwiftUI

struct WatchFieldButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(LureBrand.deep)
            .background(LureBrand.lime, in: RoundedRectangle(cornerRadius: 15))
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
    }
}

public struct WatchActiveSessionView: View {
    private enum Page {
        case controls, dashboard
    }

    @ObservedObject private var workoutManager = FishingWorkoutManager.shared
    @State private var showingStopConfirm = false
    @State private var page: Page = .dashboard
    @ScaledMetric(relativeTo: .title2) private var primaryValueSize: CGFloat = 26
    @ScaledMetric(relativeTo: .body) private var secondaryValueSize: CGFloat = 19
    @ScaledMetric(relativeTo: .caption2) private var captionSize: CGFloat = 10

    public init() {}

    public var body: some View {
        TabView(selection: $page) {
            controls.tag(Page.controls)

            ViewThatFits(in: .vertical) {
                dashboard.fixedSize(horizontal: false, vertical: true)
                ScrollView { dashboard }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .tag(Page.dashboard)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Color.black.ignoresSafeArea())
        .confirmationDialog("结束本次出钓？", isPresented: $showingStopConfirm, titleVisibility: .visible) {
            Button("结束并保存", role: .destructive) {
                Task { await workoutManager.stopSession() }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(workoutManager.sceneName)
                .font(.system(size: captionSize))
                .foregroundStyle(LureBrand.mist)
                .lineLimit(1)
            HStack(alignment: .top, spacing: 9) {
                metric(workoutManager.isPaused ? "已暂停" : "作钓时长",
                       value: elapsed, size: primaryValueSize)
                metric("累计抛投", value: "\(workoutManager.totalCastsCount)",
                       size: primaryValueSize, tint: LureBrand.lime)
            }

            catchButton

            HStack(alignment: .top, spacing: 5) {
                metric("心率", value: workoutManager.currentHeartRate.map { "\(Int($0))" } ?? "—",
                       unit: "bpm", symbol: "heart.fill", size: secondaryValueSize)
                metric("热量", value: workoutManager.activeCalories.map { "\(Int($0))" } ?? "—",
                       unit: "kcal", symbol: "flame.fill", size: secondaryValueSize)
                metric("峰值", value: String(format: "%.1f", workoutManager.maxCastGForce),
                       unit: "G", symbol: "bolt.fill", size: secondaryValueSize)
            }

            if let notice = workoutManager.healthNotice {
                Text(notice).font(.caption2).foregroundStyle(.orange)
            }
            if let error = workoutManager.storageError {
                Text(error).font(.caption2).foregroundStyle(.red)
                Button("重试保存") { workoutManager.checkpoint() }
            }
        }
        .padding(.horizontal, 5)
        .padding(.top, 1)
    }

    private func metric(
        _ label: String, value: String, unit: String? = nil, symbol: String? = nil,
        size: CGFloat, tint: Color = .white
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: captionSize * 0.9, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(label)
                    .font(.system(size: captionSize, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(LureBrand.mist)
            Text(value)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let unit {
                Text(unit)
                    .font(.system(size: captionSize))
                    .foregroundStyle(LureBrand.mist)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value == "—" ? "未记录" : [value, unit].compactMap { $0 }.joined(separator: " "))
    }

    private var catchButton: some View {
        HStack(spacing: 4) {
            Text("记中鱼")
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Text("\(workoutManager.recentCatchesCount)")
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(LureBrand.deep.opacity(0.12), in: Capsule())
        }
        .font(.footnote.weight(.bold))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44)
        .foregroundStyle(LureBrand.deep)
        .background(LureBrand.lime, in: RoundedRectangle(cornerRadius: 15))
        .contentShape(RoundedRectangle(cornerRadius: 15))
        .opacity(workoutManager.isPaused ? 0.45 : 1)
        .gesture(
            LongPressGesture(minimumDuration: 0.65)
                .exclusively(before: TapGesture())
                .onEnded { gesture in
                    switch gesture {
                    case .first: workoutManager.undoCatch()
                    case .second: workoutManager.markCatch()
                    }
                },
            including: workoutManager.isPaused ? .none : .all
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("记中鱼")
        .accessibilityValue("已记录 \(workoutManager.recentCatchesCount) 尾")
        .accessibilityHint("长按撤销最近一次记鱼")
        .accessibilityAction { workoutManager.markCatch() }
        .accessibilityAction(named: "撤销上次记鱼") { workoutManager.undoCatch() }
        .accessibilityAction(named: "打开作钓操作") { show(.controls) }
    }

    private var controls: some View {
        ScrollViewReader { scroll in
            controlList
                .onChange(of: page) { _, selected in
                    if selected == .controls { scroll.scrollTo("controls-top", anchor: .top) }
                }
        }
    }

    private var controlList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("作钓操作")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .id("controls-top")

                HStack(spacing: 6) {
                    controlButton("结束出钓", symbol: "stop.fill", tint: .red, role: .destructive) {
                        showingStopConfirm = true
                    }
                    let paused = workoutManager.isPaused
                    controlButton(paused ? "继续作钓" : "暂停作钓",
                                  symbol: paused ? "play.fill" : "pause.fill", tint: LureBrand.lime) {
                        if paused { workoutManager.resumeSession() }
                        else { workoutManager.pauseSession() }
                        if workoutManager.isPaused != paused { show(.dashboard) }
                    }
                }

                if let error = workoutManager.storageError {
                    Text(error).font(.caption2).foregroundStyle(.red)
                }

                Text("挥杆 \(workoutManager.totalCastsCount) 次").font(.footnote)
                HStack(spacing: 6) {
                    Button("挥杆 −1", systemImage: "minus") { workoutManager.adjustCasts(by: -1) }
                        .labelStyle(.iconOnly)
                        .frame(maxWidth: .infinity)
                        .disabled(workoutManager.isPaused || workoutManager.totalCastsCount == 0)
                    Button("挥杆 +1", systemImage: "plus") { workoutManager.adjustCasts(by: 1) }
                        .labelStyle(.iconOnly)
                        .frame(maxWidth: .infinity)
                        .disabled(workoutManager.isPaused)
                }
                Button("撤销上次记鱼", systemImage: "arrow.uturn.backward") { workoutManager.undoCatch() }
                    .disabled(workoutManager.isPaused || workoutManager.recentCatchesCount == 0)

                Button {
                    show(.dashboard)
                } label: {
                    Label("返回作钓数据", systemImage: "chevron.right")
                }
                .accessibilityHint("也可向左滑动返回")
            }
            .padding(.horizontal, 5)
            .padding(.bottom, 4)
        }
    }

    private func controlButton(
        _ title: String, symbol: String, tint: Color, role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.headline).accessibilityHidden(true)
                Text(title).font(.footnote.weight(.semibold))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.vertical, 3)
            .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 13))
            .contentShape(RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
    }

    private func show(_ destination: Page) {
        withAnimation { page = destination }
    }

    private var elapsed: String {
        let duration = Int(workoutManager.sessionDuration)
        let hours = duration / 3600
        let minutes = duration / 60 % 60
        let seconds = duration % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
