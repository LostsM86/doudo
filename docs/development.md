# 开发说明

## 目录和数据流

| 位置 | 职责 |
| --- | --- |
| `apps/shared/web/` | 共用待办界面、宠物素材、周报和状态逻辑 |
| `apps/macos/` | Swift 浮窗、菜单栏、定时器、系统操作和应用元数据 |
| `apps/windows/` | Electron 浮窗、系统托盘、定时器、系统操作和 preload 桥 |
| `design/` 和 `tools/` | 设计素材和 Swift 图像处理脚本 |
| `scripts/` 和 `.github/workflows/` | 本地构建、检查与 CI |
| `dist/` | Git 忽略的本地构建产物 |

页面只维护一份。构建时 macOS 将它复制到 `Contents/Resources/web/`，Windows 将它和主进程一起打入 `resources/app.asar`。macOS 启动时由 Swift 注入 `window.__STORE__`，Windows 通过隔离的 preload 获取 JSON。`normalize()` 在页面内补齐默认值并清理孤儿子任务，`post()` 将存储、窗口、提醒和 Markdown 请求交给对应平台。两个平台各自写入本机 `data.json`。直接在浏览器打开共享页面时使用 `localStorage`。

## 验证

- **macOS**运行 `./scripts/check.sh`，验证 Universal 二进制、应用元数据、共用资源和本地签名。
- **Windows**运行 `npm ci`、`npm test`、`npm run build:windows -- x64` 和 `npm run build:windows -- arm64`。Electron 冒烟测试使用临时数据目录，验证旧数据读取、任务持久化、浮窗大小、提醒界面和 Markdown 写入。测试替换文件选择器以避免弹出对话框。

需要手动验收时，从菜单栏或系统托盘退出已有实例，再启动新包。使用合成任务检查以下操作。

- 添加主任务与子任务，完成其中一项，退出应用并重新打开，确认两项和完成状态保留。
- 收起、拖动并重新展开小猫。在多显示器和不同缩放比例下检查定位，确认能通过菜单回到主屏幕右上角。
- 在菜单触发「立即提醒一次」，确认界面出现，点击喝水后检查计数。
- 生成近 7 天周报，确认测试任务出现在预览中，用原生保存对话框导出 Markdown 并查看内容。

## 发布桌面版

将变更合入主分支后，在待发布提交上创建并推送 `v*` 版本标签。`Publish desktop release` 工作流会调用两端的检查与构建任务，成功后发布 GitHub Release。

版本页的 Assets 应包含以下五项：

- `PetTodo-macos-universal.zip`
- `install-macos.sh`
- `install-windows.ps1`
- `PetTodo-windows-x64.zip`
- `PetTodo-windows-arm64.zip`

从 Release 页面检查三个 ZIP 的下载，并分别在 macOS 与 Windows 上执行 README 对应的一键安装命令，确认 `releases/latest/download/` 入口可用。
