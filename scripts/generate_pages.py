#!/usr/bin/env python3
"""Generates GitHub Pages landing page and AltStore / SideStore compatible source.json for PhotoTidy."""

import argparse
import datetime
import hashlib
import html
import json
import os
import plistlib
import shutil
from pathlib import Path


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def format_size(num_bytes: int) -> str:
    mb = num_bytes / (1024 * 1024)
    return f"{mb:.2f} MB"


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate AltStore/SideStore source.json and landing page.")
    parser.add_argument("--repo", required=True, help="GitHub repository in owner/name format")
    parser.add_argument("--version", required=True, help="Marketing version (e.g. 1.0.5)")
    parser.add_argument("--build", required=True, help="Build version integer (e.g. 5)")
    parser.add_argument("--tag", required=True, help="GitHub Release tag (e.g. v1.0.5)")
    parser.add_argument("--ipa-path", required=True, help="Path to built PhotoTidy-unsigned.ipa")
    parser.add_argument("--info-plist", default="PhotoTidy/Resources/Info.plist", help="Path to Info.plist")
    parser.add_argument(
        "--icon-path",
        default="PhotoTidy/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
        help="Path to 1024x1024 AppIcon.png",
    )
    parser.add_argument("--out-dir", default="site", help="Output directory for GitHub Pages")
    parser.add_argument(
        "--release-notes",
        default="纯本地离线 iOS 相册整理：支持按时间与地点归档、重复与连拍选优、模糊废片筛选、截图/微信杂图分离及 Apple Vision 端侧 AI 内容分类，全部操作先预览后确认。",
        help="Release description shown in AltStore/SideStore",
    )
    args = parser.parse_args()

    owner, repo_name = args.repo.split("/", 1)
    pages_base = f"https://{owner.lower()}.github.io/{repo_name}"
    source_url = f"{pages_base}/source.json"
    icon_url = f"{pages_base}/icon.png"
    repo_url = f"https://github.com/{args.repo}"
    ipa_filename = Path(args.ipa_path).name
    download_url = f"{repo_url}/releases/download/{args.tag}/{ipa_filename}"
    latest_download_url = f"{repo_url}/releases/latest/download/{ipa_filename}"

    ipa_path = Path(args.ipa_path)
    if not ipa_path.is_file():
        raise FileNotFoundError(f"IPA not found at {ipa_path}")

    ipa_size = ipa_path.stat().st_size
    ipa_sha256 = sha256_file(ipa_path)
    now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    now_date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")

    with Path(args.info_plist).open("rb") as f:
        plist_data = plistlib.load(f)

    privacy_keys = [
        k for k in plist_data.keys() if k.startswith("NS") and k.endswith("UsageDescription")
    ]
    privacy_dict = {k: str(plist_data[k]) for k in sorted(privacy_keys)}

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / ".nojekyll").write_text("", encoding="utf-8")

    icon_src = Path(args.icon_path)
    if icon_src.is_file():
        shutil.copy2(icon_src, out_dir / "icon.png")

    version_entry = {
        "version": args.version,
        "buildVersion": str(args.build),
        "date": now_iso,
        "localizedDescription": args.release_notes,
        "downloadURL": download_url,
        "size": ipa_size,
        "sha256": ipa_sha256,
        "minOSVersion": "17.0",
    }

    # Include both modern `versions` array (AltStore 2.x / SideStore latest)
    # and top-level legacy keys (`version`, `downloadURL`, `size`, ...) for broad SideStore compatibility.
    app_entry = {
        "name": str(plist_data.get("CFBundleDisplayName", "智理相册")),
        "bundleIdentifier": "com.phototidy.app",
        "developerName": owner,
        "subtitle": "纯本地离线 iOS 智能相册整理工具",
        "localizedDescription": (
            "智理相册（PhotoTidy）是一款 100% 端侧离线运行的 iPhone 相册整理 App：\n"
            "• 按拍摄年月、年份与城市自动归档建相簿（不复制文件、不额外占空间）\n"
            "• Apple Vision 特征聚类与连拍选优，自动高亮推荐保留的最佳照片\n"
            "• 本地清晰度检测，滑动阈值筛选失焦模糊废片\n"
            "• 自动分离系统截图、录屏、微信/社交杂图及表情包\n"
            "• 离线 AI 画面识别（人物、宠物、美食、风景、文档票据等 10 大类别）\n"
            "• 全部操作先预览后确认，清理的照片仅移入系统「最近删除」保留 30 天。"
        ),
        "iconURL": icon_url,
        "tintColor": "#3773F0",
        "category": "utilities",
        "version": args.version,
        "versionDate": now_iso,
        "versionDescription": args.release_notes,
        "downloadURL": download_url,
        "size": ipa_size,
        "versions": [version_entry],
        "appPermissions": {
            "entitlements": [],
            "privacy": privacy_dict,
        },
    }

    source_payload = {
        "name": "智理相册 · PhotoTidy 源",
        "identifier": "com.phototidy.source",
        "subtitle": "纯本地离线 iOS 智能相册整理工具",
        "description": "由 GitHub Actions 自动构建并持续更新的智理相册（PhotoTidy）AltStore / SideStore 官方源。",
        "iconURL": icon_url,
        "website": repo_url,
        "sourceURL": source_url,
        "tintColor": "#3773F0",
        "featuredApps": ["com.phototidy.app"],
        "apps": [app_entry],
        "news": [
            {
                "title": f"智理相册 {args.tag} 已发布",
                "identifier": f"phototidy-release-{args.tag}",
                "caption": "云端自动编译完成，点击即可安装或更新至最新版本。",
                "date": now_iso,
                "tintColor": "#3773F0",
                "notify": False,
                "appID": "com.phototidy.app",
                "url": f"{repo_url}/releases/tag/{args.tag}",
            }
        ],
    }

    (out_dir / "source.json").write_text(
        json.dumps(source_payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    escaped_source = html.escape(source_url)
    escaped_download = html.escape(download_url)
    escaped_latest = html.escape(latest_download_url)
    escaped_repo = html.escape(repo_url)
    escaped_tag = html.escape(args.tag)
    escaped_size = html.escape(format_size(ipa_size))
    escaped_sha = html.escape(ipa_sha256[:16])

    index_html = f"""<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <title>智理相册 PhotoTidy — iPhone 一键安装与更新</title>
  <style>
    :root {{
      --bg: #f5f7fb;
      --card: #ffffff;
      --text: #111827;
      --muted: #6b7280;
      --accent: #3773f0;
      --accent-dark: #2459cc;
      --border: rgba(17, 24, 39, 0.08);
    }}
    @media (prefers-color-scheme: dark) {{
      :root {{
        --bg: #0b1020;
        --card: #141c2f;
        --text: #f3f4f6;
        --muted: #9ca3af;
        --accent: #5994fa;
        --accent-dark: #3b7be8;
        --border: rgba(255, 255, 255, 0.10);
      }}
    }}
    * {{ box-sizing: border-box; }}
    body {{
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Helvetica Neue", sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.55;
      padding: 24px 16px 48px;
    }}
    .wrap {{
      max-width: 640px;
      margin: 0 auto;
    }}
    .card {{
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 22px;
      padding: 22px;
      margin-bottom: 16px;
      box-shadow: 0 10px 30px rgba(0, 0, 0, 0.05);
    }}
    .hero {{
      display: flex;
      gap: 16px;
      align-items: center;
    }}
    .hero img {{
      width: 78px;
      height: 78px;
      border-radius: 18px;
      box-shadow: 0 8px 20px rgba(55, 115, 240, 0.25);
      flex-shrink: 0;
    }}
    h1 {{
      margin: 0 0 4px;
      font-size: 22px;
    }}
    .subtitle {{
      margin: 0;
      font-size: 14px;
      color: var(--muted);
    }}
    .meta {{
      display: flex;
      flex-wrap: wrap;
      gap: 8px;
      margin-top: 14px;
    }}
    .pill {{
      font-size: 12px;
      font-weight: 600;
      padding: 4px 10px;
      border-radius: 999px;
      background: rgba(55, 115, 240, 0.12);
      color: var(--accent);
    }}
    .actions {{
      display: grid;
      gap: 10px;
      margin-top: 18px;
    }}
    .btn {{
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 8px;
      text-decoration: none;
      font-weight: 600;
      font-size: 15px;
      padding: 13px 16px;
      border-radius: 14px;
      border: 1px solid transparent;
      cursor: pointer;
      transition: transform 0.12s ease, opacity 0.12s ease;
    }}
    .btn:active {{ transform: scale(0.98); }}
    .btn-primary {{
      background: var(--accent);
      color: #fff;
    }}
    .btn-secondary {{
      background: rgba(55, 115, 240, 0.12);
      color: var(--accent);
    }}
    .btn-outline {{
      background: transparent;
      color: var(--text);
      border-color: var(--border);
    }}
    .copy-box {{
      display: flex;
      gap: 8px;
      margin-top: 10px;
    }}
    .copy-box input {{
      flex: 1;
      min-width: 0;
      padding: 10px 12px;
      border-radius: 12px;
      border: 1px solid var(--border);
      background: var(--bg);
      color: var(--text);
      font-size: 13px;
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    }}
    .copy-box button {{
      padding: 10px 14px;
      border-radius: 12px;
      border: none;
      background: var(--accent);
      color: #fff;
      font-weight: 600;
      font-size: 13px;
      cursor: pointer;
      white-space: nowrap;
    }}
    h2 {{
      margin: 0 0 10px;
      font-size: 16px;
    }}
    ol, ul {{
      margin: 0;
      padding-left: 20px;
      font-size: 14px;
      color: var(--muted);
    }}
    li {{ margin-bottom: 6px; }}
    .footer {{
      text-align: center;
      font-size: 12px;
      color: var(--muted);
      margin-top: 20px;
    }}
    .footer a {{ color: var(--accent); text-decoration: none; }}
  </style>
</head>
<body>
  <div class="wrap">
    <div class="card">
      <div class="hero">
        <img src="icon.png" alt="智理相册图标" />
        <div>
          <h1>智理相册（PhotoTidy）</h1>
          <p class="subtitle">100% 本地离线 iOS 智能相册整理 · 先预览后确认</p>
        </div>
      </div>

      <div class="meta">
        <span class="pill">版本 {escaped_tag}</span>
        <span class="pill">体积 {escaped_size}</span>
        <span class="pill">iOS 17.0+</span>
        <span class="pill">更新于 {now_date}</span>
      </div>

      <div class="actions">
        <a class="btn btn-primary" href="sidestore://source?url={escaped_source}">
          在 SideStore 中一键添加源并安装
        </a>
        <a class="btn btn-secondary" href="altstore://source?url={escaped_source}">
          在 AltStore 中一键添加源并安装
        </a>
        <a class="btn btn-outline" href="{escaped_download}">
          直接下载未签名 IPA（适用于 Sideloadly / 爱思助手）
        </a>
      </div>
    </div>

    <div class="card">
      <h2>AltStore / SideStore 订阅源链接</h2>
      <p class="subtitle">如果上方按钮未自动唤起 App，请复制下方链接手动粘贴到 SideStore 或 AltStore 的「Sources → +」中：</p>
      <div class="copy-box">
        <input id="srcUrl" type="text" readonly value="{escaped_source}" />
        <button id="copyBtn" type="button" onclick="copySource()">复制链接</button>
      </div>
    </div>

    <div class="card">
      <h2>iPhone 首次安装必看（3 步）</h2>
      <ol>
        <li><strong>自签安装</strong>：用 SideStore / AltStore 添加上方源安装，或在 Windows 电脑用 Sideloadly / 爱思助手导入上方直链下载的 <code>PhotoTidy-unsigned.ipa</code>。</li>
        <li><strong>信任证书</strong>：打开 iPhone「设置 → 通用 → VPN与设备管理」，信任你的 Apple ID 证书。</li>
        <li><strong>开启开发者模式</strong>：首次自签需打开「设置 → 隐私与安全性 → 开发者模式」并按提示重启 iPhone。</li>
      </ol>
    </div>

    <div class="card">
      <h2>隐私与安全承诺</h2>
      <ul>
        <li>所有 AI 分类、重复聚类、清晰度评分均在 iPhone 本地运行，绝不上传任何照片。</li>
        <li>所有建相簿与删除均先弹出预览确认页，清理的照片仅移入系统「最近删除」保留 30 天。</li>
        <li>SHA-256 前缀：<code>{escaped_sha}…</code> · <a href="{escaped_latest}" style="color: var(--accent);">最新版本永久直链</a></li>
      </ul>
    </div>

    <div class="footer">
      <a href="{escaped_repo}">GitHub 开源仓库</a> · 由 GitHub Actions 自动编译发布
    </div>
  </div>

  <script>
    function copySource() {{
      const input = document.getElementById("srcUrl");
      const btn = document.getElementById("copyBtn");
      navigator.clipboard?.writeText(input.value).then(() => {{
        btn.textContent = "已复制";
        setTimeout(() => btn.textContent = "复制链接", 1800);
      }}).catch(() => {{
        input.select();
        document.execCommand("copy");
        btn.textContent = "已复制";
        setTimeout(() => btn.textContent = "复制链接", 1800);
      }});
    }}
  </script>
</body>
</html>
"""

    (out_dir / "index.html").write_text(index_html, encoding="utf-8")
    print(f"Generated {out_dir / 'source.json'} and {out_dir / 'index.html'} for {args.tag} ({ipa_size} bytes)")


if __name__ == "__main__":
    main()
