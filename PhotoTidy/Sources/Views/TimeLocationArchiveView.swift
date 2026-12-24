import SwiftUI

struct TimeLocationArchiveView: View {
    @EnvironmentObject private var engine: PhotoOrganizerEngine
    @State private var groupingMode: TimeGroupingMode = .byMonth
    @State private var selectedBucketIDs: Set<String> = []

    private var buckets: [ArchiveBucket] {
        engine.archiveBuckets(for: groupingMode)
    }

    private var selectedBuckets: [ArchiveBucket] {
        buckets.filter { selectedBucketIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !engine.hasScannedData {
                    emptyScanState
                } else if buckets.isEmpty {
                    ContentUnavailableView(
                        groupingMode == .byLocation ? "暂无带 GPS 定位的照片" : "暂无可归档项目",
                        systemImage: groupingMode.systemImage,
                        description: Text(groupingMode == .byLocation ? "所选时间范围内的照片未包含地理位置信息，可切换按年月或年份归档。" : "请先扫描相册后再查看归档建议。")
                    )
                } else {
                    List {
                        Section {
                            Picker("归档维度", selection: $groupingMode) {
                                ForEach(TimeGroupingMode.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                        }

                        Section {
                            ForEach(buckets) { bucket in
                                HStack(spacing: 12) {
                                    Button {
                                        toggleSelection(bucket.id)
                                    } label: {
                                        Image(systemName: selectedBucketIDs.contains(bucket.id) ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(selectedBucketIDs.contains(bucket.id) ? Color.accentColor : .secondary)
                                    }
                                    .buttonStyle(.plain)

                                    NavigationLink {
                                        ArchiveBucketDetailView(bucket: bucket)
                                            .environmentObject(engine)
                                    } label: {
                                        HStack(spacing: 12) {
                                            if let coverID = bucket.photoIDs.first {
                                                AssetThumbnailView(
                                                    assetID: coverID,
                                                    targetSize: CGSize(width: 120, height: 120)
                                                )
                                                .frame(width: 54, height: 54)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                            }

                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(bucket.title)
                                                    .font(.headline)
                                                Text("目标相簿：\(bucket.suggestedAlbumName)")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                Text(bucket.subtitle)
                                                    .font(.caption2)
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        } header: {
                            HStack {
                                Text("共 \(buckets.count) 个分组（点击可预览组内照片）")
                                Spacer()
                                Button(selectedBucketIDs.count == buckets.count ? "取消全选" : "全选") {
                                    if selectedBucketIDs.count == buckets.count {
                                        selectedBucketIDs.removeAll()
                                    } else {
                                        selectedBucketIDs = Set(buckets.map(\.id))
                                    }
                                }
                                .font(.caption)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .safeAreaInset(edge: .bottom) {
                        if !selectedBuckets.isEmpty {
                            bottomCreateBar
                        }
                    }
                }
            }
            .navigationTitle("时间与地点归档")
            .onChange(of: groupingMode) { _, _ in
                selectedBucketIDs.removeAll()
            }
        }
    }

    private var emptyScanState: some View {
        ContentUnavailableView {
            Label("尚未扫描相册", systemImage: "calendar.badge.clock")
        } description: {
            Text("扫描后将按拍摄年月、年份与城市自动生成归档预览。")
        } actions: {
            Button("立即开始扫描") {
                engine.startScan()
            }
            .buttonStyle(.borderedProminent)
            .disabled(engine.progress.isScanning)
        }
    }

    private var bottomCreateBar: some View {
        let totalCount = Set(selectedBuckets.flatMap(\.photoIDs)).count
        return VStack(spacing: 0) {
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选 \(selectedBuckets.count) 个相簿")
                        .font(.subheadline.weight(.semibold))
                    Text("共 \(totalCount) 项照片/视频，仅建索引不占空间")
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
                        title: "按\(groupingMode.title)批量归档",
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

    private func toggleSelection(_ id: String) {
        if selectedBucketIDs.contains(id) {
            selectedBucketIDs.remove(id)
        } else {
            selectedBucketIDs.insert(id)
        }
    }
}

/// Detail screen for inspecting & fine-tuning photos inside a single archive or AI category bucket before creating an album.
struct ArchiveBucketDetailView: View {
    let bucket: ArchiveBucket
    @EnvironmentObject private var engine: PhotoOrganizerEngine

    @State private var albumName: String
    @State private var selectedPhotoIDs: Set<String>
    @State private var inspectedItem: PhotoItem?

    private let columns = [
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4)
    ]

    init(bucket: ArchiveBucket) {
        self.bucket = bucket
        _albumName = State(initialValue: bucket.suggestedAlbumName)
        _selectedPhotoIDs = State(initialValue: Set(bucket.photoIDs))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("自定义目标相簿名称")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    TextField("相簿名称", text: $albumName)
                        .textFieldStyle(.roundedBorder)
                }
                .padding(.horizontal)
                .padding(.top, 8)

                HStack {
                    Text("已勾选 \(selectedPhotoIDs.count) / \(bucket.photoIDs.count) 项（点击切换勾选，长按查看大图）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(selectedPhotoIDs.count == bucket.photoIDs.count ? "全不选" : "全选") {
                        if selectedPhotoIDs.count == bucket.photoIDs.count {
                            selectedPhotoIDs.removeAll()
                        } else {
                            selectedPhotoIDs = Set(bucket.photoIDs)
                        }
                    }
                    .font(.caption.weight(.medium))
                }
                .padding(.horizontal)

                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(bucket.photoIDs, id: \.self) { photoID in
                        let isSelected = selectedPhotoIDs.contains(photoID)
                        let item = engine.item(for: photoID)

                        ZStack(alignment: .topTrailing) {
                            AssetThumbnailView(
                                assetID: photoID,
                                targetSize: CGSize(width: 240, height: 240),
                                duration: item?.mediaType == .video ? item?.duration : nil
                            )
                            .frame(height: 118)
                            .clipped()
                            .opacity(isSelected ? 1.0 : 0.45)

                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? Color.accentColor : .white)
                                .shadow(color: .black.opacity(0.45), radius: 2)
                                .padding(6)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if isSelected {
                                selectedPhotoIDs.remove(photoID)
                            } else {
                                selectedPhotoIDs.insert(photoID)
                            }
                        }
                        .onLongPressGesture {
                            if let item {
                                inspectedItem = item
                            }
                        }
                        .contextMenu {
                            if let item {
                                Button {
                                    inspectedItem = item
                                } label: {
                                    Label("查看详情与原图", systemImage: "eye")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .navigationTitle(bucket.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider()
                Button {
                    let trimmed = albumName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalName = trimmed.isEmpty ? bucket.suggestedAlbumName : trimmed
                    let orderedIDs = bucket.photoIDs.filter { selectedPhotoIDs.contains($0) }
                    engine.activeActionPlan = .createAlbums(
                        title: "创建整理相簿",
                        plans: [
                            AlbumCreationPlan(
                                albumName: finalName,
                                subtitle: "\(orderedIDs.count) 项",
                                photoIDs: orderedIDs
                            )
                        ]
                    )
                } label: {
                    Text("预览并归类到「\(albumName.isEmpty ? bucket.suggestedAlbumName : albumName)」（\(selectedPhotoIDs.count) 项）")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedPhotoIDs.isEmpty)
                .padding()
                .background(.ultraThinMaterial)
            }
        }
        .sheet(item: $inspectedItem) { item in
            PhotoDetailSheet(item: item)
        }
    }
}
