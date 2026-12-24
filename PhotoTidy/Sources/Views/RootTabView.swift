import Photos
import SwiftUI

enum MainTab: Hashable {
    case dashboard
    case timeLocation
    case duplicates
    case clutter
    case aiCategories
}

struct RootTabView: View {
    @EnvironmentObject private var engine: PhotoOrganizerEngine
    @State private var selectedTab: MainTab = .dashboard

    private var hasPhotoAccess: Bool {
        engine.authorizationStatus == .authorized || engine.authorizationStatus == .limited
    }

    var body: some View {
        Group {
            if hasPhotoAccess {
                TabView(selection: $selectedTab) {
                    DashboardView(selectedTab: $selectedTab)
                        .tabItem {
                            Label("概览", systemImage: "sparkles")
                        }
                        .tag(MainTab.dashboard)

                    TimeLocationArchiveView()
                        .tabItem {
                            Label("时间地点", systemImage: "calendar")
                        }
                        .tag(MainTab.timeLocation)

                    DuplicatesAndBlurView()
                        .tabItem {
                            Label("去重废片", systemImage: "square.on.square")
                        }
                        .tag(MainTab.duplicates)
                        .badge(engine.similarityGroups.count + engine.blurryItems.count)

                    ClutterCleanupView()
                        .tabItem {
                            Label("截图杂图", systemImage: "iphone.gen3")
                        }
                        .tag(MainTab.clutter)
                        .badge(engine.totalClutterCount)

                    AICategoriesView()
                        .tabItem {
                            Label("AI 分类", systemImage: "wand.and.stars")
                        }
                        .tag(MainTab.aiCategories)
                }
            } else {
                PermissionGateView()
            }
        }
        .sheet(item: $engine.activeActionPlan) { plan in
            ActionPreviewSheet(plan: plan)
                .environmentObject(engine)
        }
        .overlay(alignment: .top) {
            if let message = engine.bannerMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(message)
                        .font(.footnote.weight(.medium))
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        withAnimation { engine.bannerMessage = nil }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(0.10), radius: 8, y: 4)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: engine.bannerMessage)
        .alert("操作提示", isPresented: Binding(
            get: { engine.errorMessage != nil },
            set: { if !$0 { engine.errorMessage = nil } }
        )) {
            Button("知道了", role: .cancel) {
                engine.errorMessage = nil
            }
        } message: {
            Text(engine.errorMessage ?? "")
        }
    }
}
