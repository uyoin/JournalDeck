# JournalDeck

A macOS 15+ journal submission tracker for Taylor & Francis and Elsevier. This is an unofficial adaptation of [PaperDeck 1.2.22](https://github.com/elianafang/PaperDeck/tree/2db2f8cb934adc8ac22099509d5db4b3057aa7f1) by elianafang. The original SwiftUI desktop and mini panels, WidgetKit extension, and Elsevier reader are used under the [MIT license](LICENSE). This build has a separate identity and icon.

## 使用

将 JournalDeck.app 移入「应用程序」并打开。应用常驻菜单栏，可以在那里显示或隐藏桌面面板。需要展示三篇稿件时，在 macOS 的「编辑小组件」中搜索 JournalDeck，添加大号「投稿明细」。中号明细最多两篇。请留意桌面和通知中心显示的稿件信息，分享屏幕前可隐藏面板并移除明细小组件。

- Taylor & Francis 的登录在本机 WebKit 窗口内完成。等待 My Articles 加载，成功后窗口会关闭。若页面要求再次验证，在面板点「重新登录」。程序只读取页面上可见的投稿卡片，不代为操作稿件。
- 在「投稿平台」中添加 Elsevier 的 Track your submission 链接。首次使用时会尝试导入本机 JournalWatch 保存的有效 Elsevier 链接。可在对应记录的右键菜单中移除。
- 保持应用运行，默认每小时检查一次。首次交互登录成功后约 90 秒进行一次后台复查。网络不可用或登录失效时保留上次记录，请查看各平台的更新时间和错误提示。系统小组件由 macOS 安排更新。
- 缓存和登录会话存放在本机。网站可能变更布局、要求二次验证或使会话过期。最终状态请以出版社网站为准。

## Build

On macOS with the macOS 15 SDK or newer, run `node tools/test-taylor.cjs` and `zsh -f tools/build-app.zsh build`. The script builds arm64 and x86_64 slices and runs a synthetic submission and widget check. The default signature is ad hoc. No developer identity or notarization is included. Do not commit tracking links, user data, or local build products.
