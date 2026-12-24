import SwiftUI

struct ClutterCleanupView: View {
    @EnvironmentObject private var engine: PhotoOrganizerEngine

    @State private var activeCategory: ClutterCategory = .screenshot
    @State private var selectedIDs: Set<String> = []
    @State private var inspectedItem: PhotoItem?

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    private var currentItems: [PhotoItem] {
        engine.clutterByCategory[activeCategory] ?? []
    }

    var body: some View {
        NavigationStack {
            Group {
                if !engine.hasScannedData {
                    emptyScanState
                } else {
                    VStack(spacing: 0) {
                        categoryFilterBar

                        if currentItems.isEmpty {
                            ContentUnavailableView(
                                "未检测到\(activeCategory.title)",
                                systemImage: activeCategory.systemImage,
                                description: Text(activeCategory.subtitle)
                            )
                        } else {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(activeCategory.title) · 共 \(currentItems.count) 项")
                                                .font(.subheadline.weight(.semibold))
                                            Text("点击选择，长按或点放大镜查看检测依据与原图")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button(isAllSelectedInActiveCategory ? "取消全选" : "全选本类") {
                                            toggleSelectAllInActiveCategory()
                                        }
                                        .font(.caption.weight(.medium))
                                    }
                                    .padding(.horizontal)

                                    LazyVGrid(columns: columns, spacing: 6) {
                                        ForEach(currentItems) { item in
                                            let isSelected = selectedIDs.contains(item.id)
                                            ZStack {
                                                AssetThumbnailView(
                                                    assetID: item.id,
                                                    targetSize: CGSize(width: 240, height: 240),
                                                    duration: item.mediaType == .video ? item.duration : nil
                                                )
                                                .frame(height: 118)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10)
                                                        .stroke(isSelected ? activeCategory.tintColor : Color.clear, lineWidth: 2.5)
                                                )

                                                VStack {
                                                    HStack {
                                                        Spacer()
                                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                            .font(.title3)
                                                            .foregroundStyle(isSelected ? activeCategory.tintColor : .white)
                                                            .shadow(color: .black.opacity(0.45), radius: 2)
                                                    }
                                                    Spacer()
                                                    HStack {
                                                        Text(item.formattedFileSize)
                                                            .font(.caption2.monospacedDigit())
                                                            .foregroundStyle(.white)
                                                            .padding(.horizontal, 5)
                                                            .padding(.vertical, 2)
                                                            .background(.black.opacity(0.6), in: Capsule())
                                                        Spacer()
                                                        Button {
                                                            inspectedItem = item
                                                        } label: {
                                                            Image(systemName: "magnifyingglass.circle.fill")
                                                                .font(.caption)
                                                                .foregroundStyle(.white)
                                                                .shadow(radius: 2)
                                                        }
                                                        .buttonStyle(.plain)
                                                    }
                                                }
                                                .padding(6)
                                            }
                                            .onTapGesture {
                                                if isSelected {
                                                    selectedIDs.remove(item.id)
                                                } else {
                                                    selectedIDs.insert(item.id)
                                                }
                                            }
                                            .onLongPressGesture {
                                                inspectedItem = item
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                }
                                .padding(.vertical, 10)
                            }
                            .safeAreaInset(edge: .bottom) {
                                bottomActionBar
                            }
                        }
                    }
                }
            }
            .navigationTitle("截图与杂图分离")
            .onChange(of: engine.allItems.count) { _, _ in
                let valid = Set(engine.allItems.map(\.id))
                selectedIDs.formIntersection(valid)
            }
            .sheet(item: $inspectedItem) { item in
                PhotoDetailSheet(item: item)
            }
        }
    }

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(ClutterCategory.allCases) { category in
                    let count = engine.clutterByCategory[category]?.count ?? 0
                    let isSelected = (category == activeCategory)
                    Button {
                        activeCategory = category
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: category.systemImage)
                                .font(.caption)
                            Text(category.title)
                                .font(.subheadline.weight(.medium))
                            Text("\(count)")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(isSelected ? Color.white.opacity(0.25) : Color.secondary.opacity(0.16), in: Capsule())
                        }
                        .foregroundStyle(isSelected ? .white : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            isSelected ? category.tintColor : Color(uiColor: .secondarySystemGroupedBackground),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var bottomActionBar: some View {
        let activeSelectedIDs = currentItems.map(\.id).filter { selectedIDs.contains($0) }
        let reclaimBytes = activeSelectedIDs.reduce(Int64(0)) { $0 + (engine.item(for: $1)?.fileSizeBytes ?? 0) }
        let sizeText = ByteCountFormatter.string(fromByteCount: reclaimBytes, countStyle: .file)

        return VStack(spacing: 8) {
            Divider()
            HStack {
                Text(activeSelectedIDs.isEmpty ? "请勾选需要处理的\(activeCategory.title)" : "已选 \(activeSelectedIDs.count) 项 · 约 \(sizeText)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal)

            HStack(spacing: 10) {
                Button {
                    let albumName = "\(engine.settings.albumPrefix)\(activeCategory.title)"
                    engine.activeActionPlan = .createAlbums(
                        title: "归类\(activeCategory.title)",
                        plans: [
                            AlbumCreationPlan(
                                albumName: albumName,
                                subtitle: "\(activeSelectedIDs.count) 项",
                                photoIDs: activeSelectedIDs
                            )
                        ]
                    )
                } label: {
                    Label("归类到相簿", systemImage: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .disabled(activeSelectedIDs.isEmpty)

                Button(role: .destructive) {
                    engine.activeActionPlan = .deleteAssets(
                        title: "清理\(activeCategory.title)",
                        reason: "分离并清理已确认的\(activeCategory.title)",
                        photoIDs: activeSelectedIDs,
                        estimatedReclaimBytes: reclaimBytes
                    )
                } label: {
                    Label("移入最近删除", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .disabled(activeSelectedIDs.isEmpty)
            }
            .padding(.horizontal)
            .padding(.bottom, 12)
        }
        .background(.ultraThinMaterial)
    }

    private var emptyScanState: some View {
        ContentUnavailableView {
            Label("尚未扫描相册", systemImage: "iphone.gen3")
        } description: {
            Text("扫描后将自动分离系统截图、录屏、微信/社交软件保存图及表情包。")
        } actions: {
            Button("立即开始扫描") {
                engine.startScan()
            }
            .buttonStyle(.borderedProminent)
            .disabled(engine.progress.isScanning)
        }
    }

    private var isAllSelectedInActiveCategory: Bool {
        !currentItems.isEmpty && currentItems.allSatisfy { selectedIDs.contains($0.id) }
    }

    private func toggleSelectAllInActiveCategory() {
        let ids = currentItems.map(\.id)
        if isAllSelectedInActiveCategory {
            selectedIDs.subtract(ids)
        } else {
            selectedIDs.formUnion(ids)
        }
    }
}
