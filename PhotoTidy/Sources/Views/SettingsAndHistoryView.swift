import SwiftUI

struct SettingsAndHistoryView: View {
    @EnvironmentObject private var engine: PhotoOrganizerEngine
    @Environment(\.dismiss) private var dismiss
    @State private var showClearCacheConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section("扫描与整理偏好") {
                    Picker("默认扫描范围", selection: Binding(
                        get: { engine.settings.scope },
                        set: { value in engine.updateSettings { $0.scope = value } }
                    )) {
                        ForEach(ScanScope.allCases) { scope in
                            Text(scope.title).tag(scope)
                        }
                    }

                    Picker("相似照片灵敏度", selection: Binding(
                        get: { engine.settings.similaritySensitivity },
                        set: { value in engine.updateSettings { $0.similaritySensitivity = value } }
                    )) {
                        ForEach(SimilaritySensitivity.allCases) { sensitivity in
                            Text(sensitivity.title).tag(sensitivity)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("模糊废片判定阈值")
                            Spacer()
                            Text("\(Int(engine.settings.blurThreshold)) 分")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { engine.settings.blurThreshold },
                                set: { value in engine.updateSettings { $0.blurThreshold = value } }
                            ),
                            in: 10...42,
                            step: 1
                        )
                    }

                    HStack {
                        Text("相簿名称前缀")
                        TextField("例如：智理 · ", text: Binding(
                            get: { engine.settings.albumPrefix },
                            set: { value in engine.updateSettings { $0.albumPrefix = value } }
                        ))
                        .multilineTextAlignment(.trailing)
                    }
                }

                Section("端侧分析开关") {
                    Toggle("OCR 识别文档与票据", isOn: Binding(
                        get: { engine.settings.enableOCRForDocuments },
                        set: { value in engine.updateSettings { $0.enableOCRForDocuments = value } }
                    ))

                    Toggle("按 GPS 坐标解析拍摄城市", isOn: Binding(
                        get: { engine.settings.enableReverseGeocoding },
                        set: { value in engine.updateSettings { $0.enableReverseGeocoding = value } }
                    ))

                    Toggle("允许拉取 iCloud 缩略图进行分析", isOn: Binding(
                        get: { engine.settings.allowICloudThumbnailDownload },
                        set: { value in engine.updateSettings { $0.allowICloudThumbnailDownload = value } }
                    ))
                }

                Section("本地缓存") {
                    HStack {
                        Text("增量分析缓存占用")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: engine.cacheSizeBytes, countStyle: .file))
                            .foregroundStyle(.secondary)
                    }

                    Button("清理本地分析缓存", role: .destructive) {
                        showClearCacheConfirm = true
                    }
                }

                Section("整理记录（最近 \(engine.operationHistory.count) 条）") {
                    if engine.operationHistory.isEmpty {
                        Text("暂无已执行的整理记录")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(engine.operationHistory) { record in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Label(record.actionType.title, systemImage: record.actionType.systemImage)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(record.actionType == .movedToRecentlyDeleted ? .red : .accentColor)
                                    Spacer()
                                    Text(DateFormatters.fullDateTime.string(from: record.timestamp))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text(record.summary)
                                    .font(.footnote)
                                ForEach(record.details.prefix(4), id: \.self) { detail in
                                    Text("• \(detail)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if record.details.count > 4 {
                                    Text("等共 \(record.details.count) 条明细")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("设置与整理记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .confirmationDialog("确定清理本地分析缓存吗？", isPresented: $showClearCacheConfirm, titleVisibility: .visible) {
                Button("清理缓存", role: .destructive) {
                    Task {
                        await engine.clearCache()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("这不会影响系统相册中的任何照片，仅删除本 App 保存的端侧特征缓存，下次扫描将重新分析。")
            }
        }
    }
}
