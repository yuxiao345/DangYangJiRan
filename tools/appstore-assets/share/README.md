# 分享卡片（链接分享用，非 App Store 素材）

| 文件 | 用途 |
|---|---|
| `index.html` | 带 Open Graph 标签的分享页副本（线上版在公开仓库 `qianey-legal` 的 `app.html`） |
| `card.png` | 2400×1260 海报（图标 + App 截图 + 二维码），OG 标准比例 1200×630 的 2x |
| `icon.jpg` | App Store 官方图标 512×512 |

## 用途

把 `https://yuxiao345.github.io/qianey-legal/app.html` 发到微信 / 飞书 / Slack，
对方看到的是带大图缩略图的富链接卡片，点击跳 App Store。
微信不解析 App Store 页面，只认 OG 标签，所以必须走这个页。

## 注意

1. **这套图不用于 App Store 上传**——App Store 的创意素材规格（21:9 页眉 / 3:2 搜索）走 `make_banner.swift`，别混用。
2. **公开副本在 `qianey-legal` 仓库**（Pages 已开），本仓库是素材备份；本仓库若为私有，raw 链接不可外部访问。
3. 改这张图后记得同步更新 `qianey-legal` 里的 `app.html` 与 `share/`。
