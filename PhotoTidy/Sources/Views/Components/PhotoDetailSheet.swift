import SwiftUI

/// Full-resolution inspection sheet displaying EXIF metadata, sharpness/aesthetics metrics, Vision AI tags, and clutter reasons.
struct PhotoDetailSheet: View {
    let item: PhotoItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AssetThumbnailView(
                        assetID: item.id,
                        targetSize: CGSize(width: 1400, height: 1400),
                        contentMode: .fit,
                        highQuality: true,
                        duration: item.mediaType == .video ? item.duration : nil
                    )
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 260, maxHeight: 420)
                    .background(Color.black.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // Basic info card
                    GroupBox {
                        VStack(spacing: 10) {
                            infoRow("拍摄时间", value: item.formattedDate)
                            Divider()
                            infoRow("分辨率与大小", value: "\(item.resolutionText) · \(item.formattedFileSize)")
                            Divider()
                            infoRow("原始文件名", value: item.originalFilename.isEmpty ? "未记录" : item.originalFilename)
                            if let city = item.locationCity, !city.isEmpty {
                                Divider()
                                infoRow("拍摄地点", value: city)
                            }
                            if !item.sourceAlbumHints.isEmpty {
                                Divider()
                                infoRow("所在相簿", value: item.sourceAlbumHints.joined(separator: "、"))
                            }
                        }
                        .font(.subheadline)
                    } label: {
                        Label("基础信息", systemImage: "info.circle.fill")
                    }

                    // Quality & AI card
                    if item.mediaType == .photo {
                        GroupBox {
                            VStack(spacing: 10) {
                                infoRow("综合选优分", value: String(format: "%.1f / 100", item.qualityScore))
                                Divider()
                                infoRow("清晰度得分", value: String(format: "%.1f / 100", item.sharpnessScore))
                                Divider()
                                infoRow("曝光均衡度", value: String(format: "%.0f%%", item.exposureScore * 100))
                                if let aesthetics = item.aestheticsScore {
                                    Divider()
                                    infoRow("Apple 美学评分", value: String(format: "%.0f / 100", aesthetics * 100))
                                }
                                Divider()
                                infoRow("相机拍摄 EXIF", value: item.hasCameraEXIF ? "有（原生相机拍摄）" : "无（可能为截图或应用保存）")
                            }
                            .font(.subheadline)
                        } label: {
                            Label("质量与选优指标", systemImage: "gauge.with.dots.needle.67percent")
                        }

                        GroupBox {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Label(item.smartCategory.title, systemImage: item.smartCategory.systemImage)
                                        .font(.headline)
                                        .foregroundStyle(item.smartCategory.tintColor)
                                    Spacer()
                                    Text(String(format: "置信度 %.0f%%", item.smartCategoryConfidence * 100))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                if item.faceCount > 0 || item.animalCount > 0 {
                                    HStack(spacing: 12) {
                                        if item.faceCount > 0 {
                                            Label("检测到 \(item.faceCount) 张人脸", systemImage: "person.fill")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if item.animalCount > 0 {
                                            Label("检测到 \(item.animalCount) 只宠物", systemImage: "pawprint.fill")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }

                                if !item.visionLabels.isEmpty {
                                    Text("端侧视觉标签：\(item.visionLabels.joined(separator: ", "))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                if !item.detectedTextSnippet.isEmpty {
                                    Text("识别文字片段：\(item.detectedTextSnippet)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                        } label: {
                            Label("本地 AI 画面识别", systemImage: "wand.and.stars")
                        }
                    }

                    if let clutterCategory = item.clutterCategory {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 6) {
                                Label(clutterCategory.title, systemImage: clutterCategory.systemImage)
                                    .font(.headline)
                                    .foregroundStyle(clutterCategory.tintColor)
                                if let reason = item.clutterReason {
                                    Text("识别依据：\(reason)")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } label: {
                            Label("截图与杂图标记", systemImage: "tag.fill")
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("照片详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .multilineTextAlignment(.trailing)
        }
    }
}
