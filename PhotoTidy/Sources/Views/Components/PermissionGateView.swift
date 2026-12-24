import Photos
import PhotosUI
import SwiftUI
import UIKit

/// Handles iOS Photo Library permission requests, denied-state recovery, and limited-access upgrade banner.
struct PermissionGateView: View {
    @EnvironmentObject private var engine: PhotoOrganizerEngine

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 108, height: 108)
                Image(systemName: "photo.stack.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(spacing: 10) {
                Text("欢迎使用智理相册")
                    .font(.title.bold())
                Text("100% 手机本地离线智能整理你的 iPhone 相册")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 12) {
                featureBullet(icon: "lock.shield.fill", color: .green, text: "纯本地运行：调用 Apple Vision 端侧引擎，照片绝不上传云端")
                featureBullet(icon: "eye.fill", color: .blue, text: "先预览后执行：建相簿、清理重复或废片全部经你确认才生效")
                featureBullet(icon: "arrow.uturn.backward.circle.fill", color: .orange, text: "误删可找回：清理的照片仅移入系统「最近删除」保留 30 天")
            }
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)

            Spacer()

            if engine.authorizationStatus == .denied || engine.authorizationStatus == .restricted {
                VStack(spacing: 12) {
                    Text("当前尚未开启相册访问权限，请前往系统「设置」允许访问全部照片。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Text("前往系统设置开启权限")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal)
            } else {
                Button {
                    Task {
                        await engine.requestPhotoPermission()
                    }
                } label: {
                    Text("授权访问系统相册")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal)
            }
        }
        .padding(.bottom, 28)
    }

    private func featureBullet(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 22)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
        }
    }
}

struct LimitedAccessBanner: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
            Text("当前仅授权「部分照片」，可添加更多照片或切换为完全访问。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("选择照片") {
                presentLimitedPicker()
            }
            .font(.caption.weight(.semibold))
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private func presentLimitedPicker() {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootVC = (scene.keyWindow ?? scene.windows.first)?.rootViewController else {
            return
        }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: rootVC)
    }
}
