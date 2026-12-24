import Photos
import SwiftUI

struct DashboardView: View {
    @Binding var selectedTab: MainTab
    @EnvironmentObject private var engine: PhotoOrganizerEngine
    @State private var showSettings = false

    private let metricColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if engine.authorizationStatus == .limited {
                        LimitedAccessBanner()
                    }

                    scanControlCard

                    if engine.hasScannedData {
                        summaryMetricsGrid
                        quickGuidesCard
                    } else if !engine.progress.isScanning {
                        onboardingPreviewCard
                    }

                    privacyPledgeCard
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("智理相册")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置与整理记录")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsAndHistoryView()
                    .environmentObject(engine)
            }
        }
    }

    private var scanControlCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(engine.hasScannedData ? "本地分析已就绪" : "开始整理你的 iPhone 相册")
                        .font(.title3.bold())
                    if let lastDate = engine.lastScanDate {
                        Text("上次扫描：\(DateFormatters.fullDateTime.string(from: lastDate)) · 共 \(engine.allItems.count) 项")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("扫描仅做只读分析，任何建相簿或清理都会先预览再确认")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }

            // Scan scope picker
            HStack {
                Label("扫描范围", systemImage: "clock")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Picker("扫描范围", selection: Binding(
                    get: { engine.settings.scope },
                    set: { newScope in engine.updateSettings { $0.scope = newScope } }
                )) {
                    ForEach(ScanScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.menu)
                .disabled(engine.progress.isScanning)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))

            if engine.progress.isScanning {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(engine.progress.phaseTitle)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        if engine.progress.totalCount > 0 {
                            Text("\(Int(engine.progress.fractionCompleted * 100))%")
                                .font(.caption.monospacedDigit().bold())
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    ProgressView(value: engine.progress.fractionCompleted)
                        .tint(Color.accentColor)
                    if !engine.progress.currentHint.isEmpty {
                        Text(engine.progress.currentHint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button(role: .destructive) {
                        engine.cancelScan()
                    } label: {
                        Text("停止扫描")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, 4)
                }
            } else {
                Button {
                    engine.startScan()
                } label: {
                    Label(
                        engine.hasScannedData ? "重新扫描（支持增量缓存）" : "立即开始本地智能扫描",
                        systemImage: "magnifyingglass"
                    )
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var summaryMetricsGrid: some View {
        let totalReclaim = engine.totalDuplicateReclaimBytes + engine.totalBlurryBytes + engine.totalClutterBytes
        let totalReclaimText = ByteCountFormatter.string(fromByteCount: totalReclaim, countStyle: .file)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("分析结果总览")
                    .font(.headline)
                Spacer()
                if totalReclaim > 0 {
                    Text("潜在可释放约 \(totalReclaimText)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.12), in: Capsule())
                }
            }

            LazyVGrid(columns: metricColumns, spacing: 12) {
                metricCard(
                    title: "相似与连拍",
                    value: "\(engine.similarityGroups.count) 组",
                    detail: "建议清理 \(engine.totalDuplicateCandidateIDs.count) 张",
                    icon: "square.on.square",
                    color: .blue
                ) {
                    selectedTab = .duplicates
                }

                metricCard(
                    title: "模糊废片",
                    value: "\(engine.blurryItems.count) 张",
                    detail: ByteCountFormatter.string(fromByteCount: engine.totalBlurryBytes, countStyle: .file),
                    icon: "camera.metering.unknown",
                    color: .orange
                ) {
                    selectedTab = .duplicates
                }

                metricCard(
                    title: "截图与杂图",
                    value: "\(engine.totalClutterCount) 项",
                    detail: ByteCountFormatter.string(fromByteCount: engine.totalClutterBytes, countStyle: .file),
                    icon: "iphone.gen3",
                    color: .purple
                ) {
                    selectedTab = .clutter
                }

                metricCard(
                    title: "AI 画面分类",
                    value: "\(engine.aiCategoryBuckets.count) 类",
                    detail: "按人像/宠物/美食/文档等",
                    icon: "wand.and.stars",
                    color: .pink
                ) {
                    selectedTab = .aiCategories
                }
            }
        }
    }

    private func metricCard(
        title: String,
        value: String,
        detail: String,
        icon: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: icon)
                        .font(.title3)
                        .foregroundStyle(color)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Text(value)
                    .font(.title2.bold())
                    .foregroundStyle(.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var quickGuidesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("按时间与地点归档")
                .font(.headline)

            let monthCount = engine.archiveBuckets(for: .byMonth).count
            let cityCount = engine.archiveBuckets(for: .byLocation).count

            Button {
                selectedTab = .timeLocation
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.title2)
                        .foregroundStyle(.teal)
                        .frame(width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已识别 \(monthCount) 个月份 · \(cityCount) 个拍摄地点")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("点击预览并按年月、年份或城市批量建相簿")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
        }
    }

    private var onboardingPreviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("四大核心能力（离线可用）")
                .font(.headline)

            capabilityRow(icon: "calendar", color: .teal, title: "时间与地点归档", desc: "按年月、年份或拍摄城市自动分组，一键预览并创建系统相簿")
            Divider()
            capabilityRow(icon: "square.on.square", color: .blue, title: "连拍选优与模糊筛查", desc: "端侧 Vision 特征聚类 + 清晰度与美学评分，推荐保留最佳一张")
            Divider()
            capabilityRow(icon: "iphone.gen3", color: .purple, title: "截图、录屏与微信杂图分离", desc: "结合系统标记、应用相簿、文件名与 EXIF 识别杂图，支持归类或清理")
            Divider()
            capabilityRow(icon: "wand.and.stars", color: .pink, title: "本地 AI 画面智能分类", desc: "离线识别人物、宠物、美食、风景、文档票据等 10 大场景")
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func capabilityRow(icon: String, color: Color, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(desc)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var privacyPledgeCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(.green)
                .font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text("纯本地隐私保护")
                    .font(.subheadline.weight(.semibold))
                Text("所有视觉识别、相似度聚类与清晰度分析均在你的 iPhone 端侧完成，绝不上传照片；所有归类与删除操作均先预览再确认。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}
