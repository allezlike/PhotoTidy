import SwiftUI

/// Universal preview-first confirmation sheet required before EVERY album creation or photo deletion.
struct ActionPreviewSheet: View {
    let plan: PendingActionPlan
    @EnvironmentObject private var engine: PhotoOrganizerEngine
    @Environment(\.dismiss) private var dismiss

    private let previewColumns = [
        GridItem(.adaptive(minimum: 72, maximum: 92), spacing: 6)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch plan {
                    case .createAlbums(let title, let albumPlans):
                        createAlbumsContent(title: title, albumPlans: albumPlans)
                    case .deleteAssets(let title, let reason, let photoIDs, let reclaimBytes):
                        deleteAssetsContent(title: title, reason: reason, photoIDs: photoIDs, reclaimBytes: reclaimBytes)
                    }
                }
                .padding()
            }
            .navigationTitle("执行前确认预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(engine.isExecutingAction)
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomActionBar
            }
        }
        .interactiveDismissDisabled(engine.isExecutingAction)
    }

    @ViewBuilder
    private func createAlbumsContent(title: String, albumPlans: [AlbumCreationPlan]) -> some View {
        let uniquePhotoCount = Set(albumPlans.flatMap(\.photoIDs)).count

        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "folder.badge.plus")
                .font(.title3.bold())
            Text("即将创建或更新 \(albumPlans.count) 个系统相簿，共涉及 \(uniquePhotoCount) 项照片/视频。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }

        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.shield.fill")
                .foregroundStyle(.green)
                .font(.title3)
            Text("安全提示：iOS 相簿归类仅建立索引引用，不会复制照片文件、不会额外占用手机空间，也不会删除任何原图；同名相簿会自动增量追加。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))

        ForEach(albumPlans) { albumPlan in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(albumPlan.albumName)
                        .font(.headline)
                    Spacer()
                    Text("\(albumPlan.photoIDs.count) 项")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(albumPlan.photoIDs.prefix(12), id: \.self) { photoID in
                            AssetThumbnailView(
                                assetID: photoID,
                                targetSize: CGSize(width: 140, height: 140)
                            )
                            .frame(width: 62, height: 62)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        if albumPlan.photoIDs.count > 12 {
                            Text("+\(albumPlan.photoIDs.count - 12)")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                                .frame(width: 62, height: 62)
                                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    @ViewBuilder
    private func deleteAssetsContent(
        title: String,
        reason: String,
        photoIDs: [String],
        reclaimBytes: Int64
    ) -> some View {
        let sizeText = ByteCountFormatter.string(fromByteCount: reclaimBytes, countStyle: .file)

        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "trash")
                .font(.title3.bold())
                .foregroundStyle(.red)
            Text("共 \(photoIDs.count) 项待清理，预计可释放约 \(sizeText) 存储空间。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("清理说明：\(reason)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }

        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .foregroundStyle(.orange)
                .font(.title3)
            Text("双重安全保护：点击下方按钮后，iOS 系统会再次弹出确认提示；确认后照片仅会移入系统相册「最近删除」，30 天内随时可以一键恢复。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))

        Text("待移入「最近删除」的照片预览（显示前 \(min(photoIDs.count, 60)) 项）")
            .font(.subheadline.weight(.medium))

        LazyVGrid(columns: previewColumns, spacing: 6) {
            ForEach(photoIDs.prefix(60), id: \.self) { photoID in
                AssetThumbnailView(
                    assetID: photoID,
                    targetSize: CGSize(width: 160, height: 160),
                    duration: engine.item(for: photoID)?.mediaType == .video ? engine.item(for: photoID)?.duration : nil
                )
                .frame(height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var bottomActionBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Button("再看看") {
                    dismiss()
                }
                .buttonStyle(.bordered)
                .disabled(engine.isExecutingAction)

                Button(role: isDeletePlan ? .destructive : nil) {
                    Task {
                        let ok = await engine.executePendingAction(plan)
                        if ok {
                            dismiss()
                        }
                    }
                } label: {
                    HStack {
                        if engine.isExecutingAction {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(confirmButtonTitle)
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(isDeletePlan ? .red : .accentColor)
                .disabled(engine.isExecutingAction)
            }
            .padding()
            .background(.ultraThinMaterial)
        }
    }

    private var isDeletePlan: Bool {
        if case .deleteAssets = plan { return true }
        return false
    }

    private var confirmButtonTitle: String {
        if engine.isExecutingAction {
            return "正在执行..."
        }
        switch plan {
        case .createAlbums(_, let plans):
            return "确认创建并归类（\(plans.count) 个相簿）"
        case .deleteAssets(_, _, let ids, _):
            return "确认移入「最近删除」（\(ids.count) 项）"
        }
    }
}
