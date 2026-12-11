# 开发说明

## 目录和数据流

| 位置 | 职责 |
| --- | --- |
| `apps/macos/Sources/` | Swift 原生入口、悬浮窗口、菜单栏、定时器和系统操作 |
| `apps/macos/Info.plist` | 应用名称、标识、可执行文件和最低系统版本 |
| `apps/macos/Resources/` | 随应用打包的 ICNS 图标、Web 页面和宠物图片 |
| `design/` | 图标原图等设计源素材 |
| `tools/` | 可以独立运行的 Swift 图像处理脚本 |
| `scripts/` 和 `.github/workflows/` | 本地检查命令和调用同一命令的 CI |
| `dist/` | Git 忽略的本地构建产物 |

原生窗口使用 WKWebView 从应用包的 `Contents/Resources/web/index.html` 读取界面。启动时 Swift 读取 `~/Library/Application Support/PetTodo/data.json`，通过 `window.__STORE__` 注入。页面在 `normalize()` 补齐默认值并清理没有父级的子任务引用，然后通过 `bridge` 发送保存、窗口调整、提醒和 Markdown 导出请求。写入由 Swift 完成。直接在浏览器预览页面时，网页使用本地存储，原生菜单和系统操作在应用内验证。

## 验证

在 Apple Silicon Mac 上运行 `./scripts/check.sh`。脚本重新构建应用，检查 `Info.plist`、arm64 二进制、打包资源和本地签名。GitHub Actions 在推送和 PR 时运行同一个命令。

需要检查交互时，从菜单栏退出已有「任务喵」实例，打开 `dist/任务喵.app`，再选取与改动有关的步骤：

- **待办和保存**：用合成文字创建待办和子任务，完成其中一项。退出并重新打开，检查待办和状态是否保留。
- **宠物和浮窗**：收起、展开并拖动窗口，确认小猫图片加载，菜单栏仍能展开面板。
- **提醒**：在菜单栏触发「立即提醒一次」，确认界面出现，点击喝水后观察计数。
- **周报**：生成近 7 天周报，确认测试任务出现在预览中，导出 `.md` 到临时目录并检查内容。
