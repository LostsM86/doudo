# doudo 仓库指引

当前交付的是「任务喵」macOS 桌面宠物待办，采用 Swift、AppKit 和本地 WKWebView。账号、插件市场和多端数据互通是 README 中的项目愿景。按当前任务范围修改。

## 按任务找入口

| 改动 | 入口 |
| --- | --- |
| 浮窗、菜单栏、定时提醒、文件存储 | [`apps/macos/Sources/main.swift`](apps/macos/Sources/main.swift) |
| 待办和子任务、宠物交互、周报、页面样式 | [`apps/macos/Resources/web/index.html`](apps/macos/Resources/web/index.html) |
| 应用元数据、图标与打包 | [`apps/macos/Info.plist`](apps/macos/Info.plist)、[`apps/macos/Resources/`](apps/macos/Resources/)、[`build.sh`](build.sh) |
| UI 与原生桥接、数据兼容和验证方法 | [开发说明](docs/development.md) |
| 提交流程 | [贡献指南](CONTRIBUTING.md) |

## 修改约定

- 优先复用 Swift 和内嵌 Web 界面已有的实现。修改桥接消息时，对照 JavaScript 的 `post()` 与 Swift 的消息处理方法。
- 改动应用标识、数据路径或 JSON 格式前，确认现有用户的数据仍能读取。测试使用合成任务，个人数据和构建产物保留在本地。
- 保留纯目录移动的应用文件内容，便于用 Git 检查重命名。

## 验证

应用源码、资源或构建脚本有改动时，在 macOS 上运行 `./scripts/check.sh`。涉及交互或存储时，再按开发说明检查对应路径。交付时注明实际执行的检查。
