# 智理相册（PhotoTidy）— 纯本地离线 iOS 智能相册整理工具

**智理相册（PhotoTidy）** 是一款专为 iPhone 打造的原生 SwiftUI 相册整理 App（支持 **iOS 17.0+**，在 iOS 18+ 上额外启用 Apple 原生图像美学评分引擎）。

所有 AI 画面识别、连拍选优、模糊废片筛选与截图杂图检测全部在你的 **iPhone 本地离线运行**，照片绝不上传任何云端服务器；所有归类建相簿与删除操作均坚持 **「先预览，再确认」** 原则，误删的照片也会保留在系统相册的 **「最近删除」** 中 30 天。

---

## 核心功能

1. **按时间与地点自动归档**
   - 支持按 **年月**（如 `智理 · 2026年12月`）、**年份** 或 **拍摄城市**（基于 GPS 逆地理编码 + 2km 网格缓存，中文地名展示）预览分组。
   - 支持点进分组微调照片与自定义相簿名称；写入系统相册仅建立相簿索引，**不复制照片、不占用额外存储空间**，同名相簿自动去重增量追加。

2. **重复 / 相似照片聚类与连拍选优 + 模糊废片筛查**
   - 结合 **Apple Vision 特征向量（`VNGenerateImageFeaturePrintRequest` Revision 2）**、**64-bit 感知哈希（dHash）** 与 **时间窗口聚类**，既能发现连拍/连续重拍，也能找出跨日期保存的重复图片。
   - 综合清晰度（拉普拉斯方差）、曝光均衡度、分辨率、收藏标记以及 iOS 18+ `VNCalculateImageAestheticsScoresRequest` 美学评分，自动高亮 **「推荐保留」** 的最佳画质照片。
   - 提供可实时拖动的 **模糊判定阈值滑块**，预览每一张失焦废片后一键安全移入「最近删除」。

3. **截图、录屏与微信等社交杂图自动分离**
   - 自动区分四大类杂图：**系统截图**、**屏幕录制**、**微信/QQ/小红书/微博等社交软件保存图及聊天长截图**、**表情包与 GIF 小图**。
   - 综合利用 iOS 系统标记、第三方应用相簿归属（如「微信」「小红书」）、文件名特征、本地 EXIF 缺失与长宽比进行判定，并在照片详情页展示具体识别依据。
   - 选中后既可以 **归类到专属相簿**，也可以 **预览后移入最近删除** 释放空间。

4. **100% 本地离线 AI 画面内容分类**
   - 端侧调用 Apple Vision（通用图像分类 + 人脸检测 + 宠物识别 + 快速中英文 OCR），自动划分 **人物人像、宠物动物、美食餐饮、风景旅行、文档票据、建筑城市、花卉植物、交通车辆、日常室内、其他画面** 10 大类别。
   - 文档票据识别结合中英文 OCR 关键词（发票、收据、订单、身份证、登机牌、火车票、快递等），精准归集重要凭证。

5. **增量扫描缓存与整理记录**
   - 本地持久化已分析照片的特征缓存，再次扫描只需处理新增或改动过的照片，大幅缩短耗时。
   - 完整记录每次新建相簿与移入「最近删除」的操作明细。

---

## 没有 Mac 如何一键云端构建 IPA（GitHub Actions）

本项目已内置 `.github/workflows/build-ipa.yml`，利用 GitHub 免费的 `macos-26` 云端构建环境自动生成 `PhotoTidy-unsigned.ipa`：

### 第 1 步：上传项目到你的 GitHub 仓库
1. 登录 [GitHub](https://github.com)，新建一个仓库（公开或私有均可，例如 `PhotoTidy`；公开仓库可免费无限使用 macOS Actions）。
2. 将本仓库代码推送到 `main` 分支（或直接在 GitHub 网页上传文件）。

### 第 2 步：自动或手动触发构建
1. 打开你的 GitHub 仓库，点击顶部标签栏的 **Actions**。
2. 推送到 `main` 分支后会自动运行 **Build Unsigned iOS IPA**（也可以在左侧点进该工作流，点击右侧 **Run workflow** 手动触发）。
3. 等待约 3～5 分钟，构建通过后点进该次运行记录，在页面底部的 **Artifacts** 区域点击下载 **`PhotoTidy-unsigned-ipa`**，解压即可得到 `PhotoTidy-unsigned.ipa`。

> 提示：如果你推送了版本标签（例如 `git tag v1.0.0 && git push origin v1.0.0`），工作流还会自动在仓库的 **Releases** 页面直接发布 `PhotoTidy-unsigned.ipa`。

---

## 如何自签安装到 iPhone（无需 Mac）

下载到 `PhotoTidy-unsigned.ipa` 后，可任选以下常见工具用你自己的免费 Apple ID 自签安装（本项目不含付费证书专属 Entitlements，完全兼容免费 Apple ID）：

### 方式一：Sideloadly（Windows 电脑最省心，推荐）
1. 在 Windows 电脑下载安装 [Sideloadly](https://sideloadly.io/) 与官方版 iTunes / iCloud（非微软商店版）。
2. 用数据线将 iPhone 连接电脑，在手机上点「信任此电脑」。
3. 打开 Sideloadly，把 `PhotoTidy-unsigned.ipa` 拖进 IPA 图标区域，输入你的 Apple ID，点击 **Start** 即可自动签名并安装到 iPhone。
4. 后续可勾选 **Wi-Fi Refresh**，同一 Wi-Fi 下自动续签。

### 方式二：SideStore / AltStore（支持脱机 Wi-Fi 续签）
1. 按 [SideStore](https://sidestore.io/) 或 [AltStore](https://altstore.io/) 官网指引完成首次环境配置。
2. 将 `PhotoTidy-unsigned.ipa` 发送到 iPhone「文件」App 中，在 SideStore / AltStore 内点击左上角 `+` 导入即可签名安装。
3. SideStore 安装完成后可直接在手机本地完成 7 天自动/一键续签，不再依赖电脑。

### 方式三：爱思助手（Windows）
1. 打开爱思助手，连接 iPhone，进入 **工具箱 → IPA 签名**。
2. 添加 `PhotoTidy-unsigned.ipa`，选择 **使用 Apple ID 签名**，签名完成后点击安装。

### 首次在 iPhone 上打开的必做步骤
1. **信任开发者证书**：打开 iPhone **设置 → 通用 → VPN与设备管理**，点进你的 Apple ID 证书并点击 **信任**。
2. **开启开发者模式**（iOS 16+ 首次自签必做）：打开 **设置 → 隐私与安全性 → 开发者模式**，打开开关并按提示重启 iPhone。
3. 打开桌面上的 **「智理相册」**，授予「完全访问照片」权限即可开始本地整理！

> 说明：使用免费个人 Apple ID 自签的 App 有效期为 7 天，到期前用上述工具一键续签即可，**续签不会丢失 App 内的缓存和整理记录**；若拥有 TrollStore（巨魔商店）环境或个人开发者证书，则无 7 天限制。

---

## 工程结构

```text
PhotoTidy/
├── .github/workflows/build-ipa.yml        # macos-15 自动测试 + 打包无签名 IPA
├── project.yml                            # XcodeGen 工程配置（iOS 17.0+）
├── PhotoTidy/
│   ├── Resources/
│   │   ├── Info.plist                     # 相册隐私权限文案与本地化配置
│   │   └── Assets.xcassets/               # AccentColor 与 1024×1024 AppIcon
│   └── Sources/
│       ├── App/PhotoTidyApp.swift         # App 入口
│       ├── Models/                        # 照片模型、扫描设置、增量缓存模型
│       ├── Services/
│       │   ├── PhotoLibraryService.swift  # PhotoKit 读写、安全删除、相簿去重写入
│       │   ├── VisionAnalysisService.swift # 本地 Apple Vision 分类/人脸/宠物/OCR/美学
│       │   ├── ImageQualityAnalyzer.swift # CoreGraphics 清晰度/曝光/64-bit dHash
│       │   ├── SimilarityClusterer.swift  # 特征向量 + dHash + 并查集相似聚类
│       │   ├── ClutterDetector.swift      # 截图/录屏/微信社交杂图/表情包检测
│       │   ├── VisionTaxonomy.swift       # Vision 标签与 OCR -> 中文场景映射
│       │   ├── BestShotScorer.swift       # 综合选优评分与归档分组构建
│       │   ├── LocationResolverService.swift # 2km 网格缓存与限流逆地理编码
│       │   ├── AnalysisCacheStore.swift   # 端侧增量缓存与整理历史记录
│       │   └── PhotoOrganizerEngine.swift # 主状态协调引擎
│       └── Views/                         # 五大功能 Tab 与通用预览确认弹窗
└── PhotoTidyTests/
    └── PhotoTidyCoreTests.swift           # 核心算法 XCTest 单元测试
```
