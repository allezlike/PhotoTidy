import SwiftUI

private enum CleanupSubTab: String, CaseIterable, Identifiable {
    case similar = "相似与连拍"
    case blurry = "模糊废片"

    var id: String { rawValue }
}

struct DuplicatesAndBlurView: View {
    @EnvironmentObject private var engine: PhotoOrganizerEngine

    @State private var subTab: CleanupSubTab = .similar
    @State private var selectedForDeleteSimilar: Set<String> = []
    @State private var selectedForDeleteBlurry: Set<String> = []
    @State private var hasInitializedSimilarSelection = false
    @State private var inspectedItem: PhotoItem?

    private let gridColumns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if !engine.hasScannedData {
                    emptyScanState
                } else {
                    VStack(spacing: 0) {
                        Picker("筛查模式", selection: $subTab) {
                            ForEach(CleanupSubTab.allCases) { tab in
                                Text(tab.rawValue).tag(tab)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .padding(.vertical, 8)

                        if subTab == .similar {
                            similarPhotosContent
                        } else {
                            blurryPhotosContent
                        }
                    }
                }
            }
            .navigationTitle("去重与废片")
            .onAppear {
                syncDefaultSimilarSelectionIfNeeded()
            }
            .onChange(of: engine.similarityGroups) { _, _ in
                hasInitializedSimilarSelection = false
                syncDefaultSimilarSelectionIfNeeded()
            }
            .onChange(of: engine.allItems.count) { _, _ in
                let validIDs = Set(engine.allItems.map(\.id))
                selectedForDeleteSimilar.formIntersection(validIDs)
                selectedForDeleteBlurry.formIntersection(validIDs)
            }
            .sheet(item: $inspectedItem) { item in
                PhotoDetailSheet(item: item)
            }
        }
    }

    // MARK: - Similar & Burst Tab

    @ViewBuilder
    private var similarPhotosContent: some View {
        VStack(spacing: 0) {
            // Quick sensitivity switcher
            HStack {
                Text("相似度灵敏度")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("灵敏度", selection: Binding(
                    get: { engine.settings.similaritySensitivity },
                    set: { newValue in engine.updateSettings { $0.similaritySensitivity = newValue } }
                )) {
                    Text("严格").tag(SimilaritySensitivity.strict)
                    Text("平衡").tag(SimilaritySensitivity.balanced)
                    Text("宽松").tag(SimilaritySensitivity.loose)
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            if engine.similarityGroups.isEmpty {
                ContentUnavailableView(
                    "未发现重复或高度相似照片",
                    systemImage: "checkmark.seal.fill",
                    description: Text("你的相册非常整洁，也可以尝试将灵敏度调至「宽松」查看相近构图。")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        HStack {
                            Text("共发现 \(engine.similarityGroups.count) 组相似照片，已自动标记最佳画质保留")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("恢复默认推荐") {
                                selectedForDeleteSimilar = Set(engine.totalDuplicateCandidateIDs)
                            }
                            .font(.caption.weight(.medium))
                        }
                        .padding(.horizontal)

                        ForEach(engine.similarityGroups) { group in
                            similarityGroupCard(group)
                        }
                    }
                    .padding(.bottom, 16)
                }
                .safeAreaInset(edge: .bottom) {
                    similarBottomBar
                }
            }
        }
    }

    private func similarityGroupCard(_ group: SimilarityGroup) -> some View {
        let groupSelectedCount = group.photoIDs.filter { selectedForDeleteSimilar.contains($0) }.count

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(group.reason, systemImage: "square.on.square")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(group.photoIDs.count) 张 · 待清理 \(groupSelectedCount) 张")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(group.photoIDs, id: \.self) { photoID in
                        let isRecommendedBest = (photoID == group.recommendedKeepID)
                        let isMarkedDelete = selectedForDeleteSimilar.contains(photoID)
                        let item = engine.item(for: photoID)

                        VStack(alignment: .leading, spacing: 4) {
                            ZStack {
                                AssetThumbnailView(
                                    assetID: photoID,
                                    targetSize: CGSize(width: 260, height: 260)
                                )
                                .frame(width: 126, height: 126)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(isMarkedDelete ? Color.red : (isRecommendedBest ? Color.green : Color.clear), lineWidth: 2.5)
                                )

                                // Top-left recommended badge
                                VStack {
                                    HStack {
                                        if isRecommendedBest {
                                            Label("推荐保留", systemImage: "star.fill")
                                                .font(.caption2.bold())
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(Color.green.opacity(0.92), in: Capsule())
                                        }
                                        Spacer()
                                        Image(systemName: isMarkedDelete ? "trash.circle.fill" : "checkmark.circle.fill")
                                            .font(.title3)
                                            .foregroundStyle(isMarkedDelete ? .red : .green)
                                            .background(Color.white, in: Circle())
                                    }
                                    Spacer()
                                    HStack {
                                        if let item {
                                            Text("分 \(Int(item.qualityScore.rounded()))")
                                                .font(.caption2.monospacedDigit().weight(.semibold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(.black.opacity(0.62), in: Capsule())
                                        }
                                        Spacer()
                                        if let item {
                                            Button {
                                                inspectedItem = item
                                            } label: {
                                                Image(systemName: "magnifyingglass.circle.fill")
                                                    .font(.callout)
                                                    .foregroundStyle(.white)
                                                    .shadow(radius: 2)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                .padding(6)
                            }
                            .onTapGesture {
                                toggleDeleteCandidate(photoID, in: &selectedForDeleteSimilar)
                            }

                            if let item {
                                Text(item.formattedFileSize)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    private var similarBottomBar: some View {
        let validSelected = selectedForDeleteSimilar.filter { engine.item(for: $0) != nil }
        let reclaimBytes = validSelected.reduce(Int64(0)) { $0 + (engine.item(for: $1)?.fileSizeBytes ?? 0) }
        let sizeText = ByteCountFormatter.string(fromByteCount: reclaimBytes, countStyle: .file)

        return VStack(spacing: 0) {
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选 \(validSelected.count) 张待清理")
                        .font(.subheadline.weight(.semibold))
                    Text("预计释放约 \(sizeText)（移入最近删除）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(role: .destructive) {
                    engine.activeActionPlan = .deleteAssets(
                        title: "清理相似与重复照片",
                        reason: "保留每组推荐的高画质最佳照片，清理其余相似副本",
                        photoIDs: Array(validSelected),
                        estimatedReclaimBytes: reclaimBytes
                    )
                } label: {
                    Text("预览清理")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(validSelected.isEmpty)
            }
            .padding()
            .background(.ultraThinMaterial)
        }
    }

    // MARK: - Blurry Photos Tab

    @ViewBuilder
    private var blurryPhotosContent: some View {
        let blurry = engine.blurryItems

        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("模糊判定阈值：清晰度低于 \(Int(engine.settings.blurThreshold)) 分")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text("检出 \(blurry.count) 张")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }
                Slider(
                    value: Binding(
                        get: { engine.settings.blurThreshold },
                        set: { newVal in engine.updateSettings { $0.blurThreshold = newVal } }
                    ),
                    in: 10...42,
                    step: 1
                )
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            if blurry.isEmpty {
                ContentUnavailableView(
                    "未检测到明显模糊废片",
                    systemImage: "sparkles",
                    description: Text("当前阈值下照片均较清晰；如需更严格筛查，可适当向右微调上方阈值滑块。")
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("点击勾选待清理，长按或点放大镜查看原图")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(selectedForDeleteBlurry.count == blurry.count ? "取消全选" : "全选当前") {
                                if selectedForDeleteBlurry.count == blurry.count {
                                    selectedForDeleteBlurry.removeAll()
                                } else {
                                    selectedForDeleteBlurry = Set(blurry.map(\.id))
                                }
                            }
                            .font(.caption.weight(.medium))
                        }
                        .padding(.horizontal)

                        LazyVGrid(columns: gridColumns, spacing: 6) {
                            ForEach(blurry) { item in
                                let isSelected = selectedForDeleteBlurry.contains(item.id)

                                ZStack {
                                    AssetThumbnailView(
                                        assetID: item.id,
                                        targetSize: CGSize(width: 240, height: 240)
                                    )
                                    .frame(height: 118)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(isSelected ? Color.red : Color.clear, lineWidth: 2.5)
                                    )

                                    VStack {
                                        HStack {
                                            Spacer()
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.title3)
                                                .foregroundStyle(isSelected ? .red : .white)
                                                .shadow(color: .black.opacity(0.45), radius: 2)
                                        }
                                        Spacer()
                                        HStack {
                                            Text("清晰 \(Int(item.sharpnessScore.rounded()))")
                                                .font(.caption2.monospacedDigit().weight(.semibold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.orange.opacity(0.85), in: Capsule())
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
                                    toggleDeleteCandidate(item.id, in: &selectedForDeleteBlurry)
                                }
                                .onLongPressGesture {
                                    inspectedItem = item
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    .padding(.bottom, 16)
                }
                .safeAreaInset(edge: .bottom) {
                    blurryBottomBar
                }
            }
        }
    }

    private var blurryBottomBar: some View {
        let validIDs = selectedForDeleteBlurry.filter { engine.item(for: $0) != nil }
        let reclaimBytes = validIDs.reduce(Int64(0)) { $0 + (engine.item(for: $1)?.fileSizeBytes ?? 0) }
        let sizeText = ByteCountFormatter.string(fromByteCount: reclaimBytes, countStyle: .file)

        return VStack(spacing: 0) {
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选 \(validIDs.count) 张模糊废片")
                        .font(.subheadline.weight(.semibold))
                    Text("预计释放约 \(sizeText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(role: .destructive) {
                    engine.activeActionPlan = .deleteAssets(
                        title: "清理模糊废片",
                        reason: "本地清晰度检测低于阈值（\(Int(engine.settings.blurThreshold)) 分）",
                        photoIDs: Array(validIDs),
                        estimatedReclaimBytes: reclaimBytes
                    )
                } label: {
                    Text("预览清理")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(validIDs.isEmpty)
            }
            .padding()
            .background(.ultraThinMaterial)
        }
    }

    private var emptyScanState: some View {
        ContentUnavailableView {
            Label("尚未扫描相册", systemImage: "square.on.square")
        } description: {
            Text("扫描后将自动聚类连拍与重复照片，并筛查失焦模糊废片。")
        } actions: {
            Button("立即开始扫描") {
                engine.startScan()
            }
            .buttonStyle(.borderedProminent)
            .disabled(engine.progress.isScanning)
        }
    }

    private func syncDefaultSimilarSelectionIfNeeded() {
        guard !hasInitializedSimilarSelection, !engine.similarityGroups.isEmpty else { return }
        selectedForDeleteSimilar = Set(engine.totalDuplicateCandidateIDs)
        hasInitializedSimilarSelection = true
    }

    private func toggleDeleteCandidate(_ id: String, in set: inout Set<String>) {
        if set.contains(id) {
            set.remove(id)
        } else {
            set.insert(id)
        }
    }
}
