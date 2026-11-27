import SwiftUI
import SwiftData
import Photos
import UIKit

public struct SessionSummaryCardView: View {
    public let session: FishingSession
    @Environment(\.dismiss) private var dismiss
    @State private var exportMessage: String?
    @State private var isExporting = false

    public init(session: FishingSession) {
        self.session = session
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    infographicCard
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                    Button {
                        Task { await exportCardToPhotos() }
                    } label: {
                        Label("保存到相册", systemImage: "square.and.arrow.down")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isExporting)
                }
                .padding(20)
            }
            .background(PhoneLogStyle.background.ignoresSafeArea())
            .navigationTitle("出钓战报")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("战报", isPresented: Binding(
                get: { exportMessage != nil },
                set: { if !$0 { exportMessage = nil } }
            )) {
                Button("好", role: .cancel) { exportMessage = nil }
            } message: {
                Text(exportMessage ?? "")
            }
        }
    }

    private var infographicCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                LureBrandMark().frame(width: 35, height: 35)
                Text("LURE SPORT")
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .tracking(2.5)
                Spacer()
                if session.isSimulation {
                    Text("模拟记录").font(.caption.weight(.semibold))
                }
            }
            .foregroundStyle(LureBrand.lime)

            VStack(alignment: .leading, spacing: 5) {
                Text(session.title)
                    .font(.system(.title2, weight: .heavy))
                    .foregroundStyle(.white)
                Text(session.startTime.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline)
                    .foregroundStyle(LureBrand.mist)
            }

            Text("\(session.totalCastsCount)")
                .font(.system(size: 60, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .monospacedDigit()
                .foregroundStyle(LureBrand.lime)
                .accessibilityLabel("累计抛投 \(session.totalCastsCount) 次")
            Text("累计抛投")
                .font(.caption.weight(.semibold))
                .foregroundStyle(LureBrand.mist)
                .padding(.top, -14)
                .accessibilityHidden(true)

            Rectangle().fill(LureBrand.mist.opacity(0.30)).frame(height: 1)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) { summaryMetrics }
                VStack(alignment: .leading, spacing: 10) { summaryMetrics }
            }

            VStack(spacing: 8) {
                LabeledContent("平均心率", value: session.hasHeartRateData ? "\(Int(session.averageHeartRateBpm)) bpm" : "未记录")
                LabeledContent("活动热量", value: session.hasEnergyData ? "\(Int(session.activeCaloriesKcal)) kcal" : "未记录")
                if let combo = session.combo {
                    LabeledContent("出钓组合", value: combo.name)
                }
            }
            .font(.footnote)
            .foregroundStyle(LureBrand.mist)
        }
        .padding(21)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { LureBrand.deep.overlay { LogWaterlines() } }
        .clipped()
    }

    @ViewBuilder
    private var summaryMetrics: some View {
        let seconds = Int(session.durationSeconds)
        LogMetric(label: "中鱼 · 尾", value: "\(session.totalCatches)", onDark: true)
        LogMetric(label: "作钓时长", value: "\(seconds / 60)分\(seconds % 60)秒", onDark: true)
        LogMetric(label: "峰值 G 力", value: String(format: "%.1f", session.maxCastGForce), onDark: true)
    }

    @MainActor
    private func exportCardToPhotos() async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }
        let renderer = ImageRenderer(content: infographicCard.frame(width: 360))
        renderer.scale = 3
        guard let uiImage = renderer.uiImage else {
            exportMessage = "战报生成失败，请重试。"
            return
        }
        let authorization = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard authorization == .authorized || authorization == .limited else {
            exportMessage = "尚未允许添加照片，战报未保存。可在系统设置中为路亚运动开启添加照片权限。"
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: uiImage)
            }
            exportMessage = "战报已保存至系统相册。"
        } catch {
            exportMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}
