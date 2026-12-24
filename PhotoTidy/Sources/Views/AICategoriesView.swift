import SwiftUI

struct AICategoriesView: View {
    @EnvironmentObject private var engine: PhotoOrganizerEngine
    @State private var selectedCategoryIDs: Set<SmartCategory> = []

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var categoryBuckets: [(category: SmartCategory, bucket: ArchiveBucket)] {
        engine.aiCategoryBuckets
    }

    private var selectedBuckets: [ArchiveBucket] {
        categoryBuckets
            .filter { selectedCategoryIDs.contains($0.category) }
            .map(\.bucket)
    }

    var body: some View {
        NavigationStack {
            Group {
                if !engine.hasScannedData {
                    emptyScanState
                } else if categoryBuckets.isEmpty {
                    ContentUnavailableView(
                        "暂无可分类的照片",
                        systemImage: "wand.and.stars",
                        description: Text("请确认所选扫描范围内包含照片。")
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label("由 iPhone 端侧 Apple Vision 离线识别", systemImage: "cpu")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button(selectedCategoryIDs.count == categoryBuckets.count ? "取消全选" : "全选类别") {
                                    if selectedCategoryIDs.count == categoryBuckets.count {
                                        selectedCategoryIDs.removeAll()
                                    } else {
                                        selectedCategoryIDs = Set(categoryBuckets.map(\.category))
                                    }
                                }
                                .font(.caption.weight(.medium))
                            }
                            .padding(.horizontal)

                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(categoryBuckets, id: \.category) { entry in
                                    categoryCard(category: entry.category, bucket: entry.bucket)
                                }
                            }
                            .padding(.horizontal)
                        }
                        .padding(.vertical, 10)
                    }
                    .background(Color(uiColor: .systemGroupedBackground))
                    .safeAreaInset(edge: .bottom) {
                        if !selectedBuckets.isEmpty {
                            bottomBatchBar
                        }
                    }
                }
            }
            .navigationTitle("本地 AI 智能分类")
        }
    }

    private func categoryCard(category: SmartCategory, bucket: ArchiveBucket) -> some View {
        let isSelected = selectedCategoryIDs.contains(category)

        return ZStack(alignment: .topTrailing) {
            NavigationLink {
                ArchiveBucketDetailView(bucket: bucket)
                    .environmentObject(engine)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .bottomLeading) {
                        if let coverID = bucket.photoIDs.first {
                            AssetThumbnailView(
                                assetID: coverID,
                                targetSize: CGSize(width: 320, height: 240)
                            )
                            .frame(height: 126)
                            .frame(maxWidth: .infinity)
                            .clipped()
                        } else {
                            Rectangle()
                                .fill(category.tintColor.opacity(0.18))
                                .frame(height: 126)
                        }

                        LinearGradient(
                            colors: [.clear, .black.opacity(0.52)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                        .frame(height: 126)

                        Label(category.title, systemImage: category.systemImage)
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .padding(10)
                    }

                    HStack {
                        Text("\(bucket.photoIDs.count) 张照片")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("查看")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                }
            }
            .buttonStyle(.plain)

            Button {
                toggleSelection(category)
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : .white)
                    .shadow(color: .black.opacity(0.5), radius: 2)
                    .padding(10)
            }
            .buttonStyle(.plain)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2.5)
        )
    }

    private var bottomBatchBar: some View {
        let uniqueCount = Set(selectedBuckets.flatMap(\.photoIDs)).count

        return VStack(spacing: 0) {
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选 \(selectedBuckets.count) 个 AI 分类")
                        .font(.subheadline.weight(.semibold))
                    Text("共 \(uniqueCount) 张照片，确认后批量建相簿")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    let plans = selectedBuckets.map {
                        AlbumCreationPlan(
                            albumName: $0.suggestedAlbumName,
                            subtitle: $0.subtitle,
                            photoIDs: $0.photoIDs
                        )
                    }
                    engine.activeActionPlan = .createAlbums(
                        title: "AI 画面分类建相簿",
                        plans: plans
                    )
                } label: {
                    Text("预览建相簿")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .background(.ultraThinMaterial)
        }
    }

    private var emptyScanState: some View {
        ContentUnavailableView {
            Label("尚未运行本地 AI 识别", systemImage: "wand.and.stars")
        } description: {
            Text("使用 iPhone 本地 Vision 视觉引擎，自动识别人物、宠物、美食、风景、文档票据等类别。")
        } actions: {
            Button("立即开始扫描") {
                engine.startScan()
            }
            .buttonStyle(.borderedProminent)
            .disabled(engine.progress.isScanning)
        }
    }

    private func toggleSelection(_ category: SmartCategory) {
        if selectedCategoryIDs.contains(category) {
            selectedCategoryIDs.remove(category)
        } else {
            selectedCategoryIDs.insert(category)
        }
    }
}
