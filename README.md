<p align="center">
  <img src="design/app-icon.png" width="112" alt="任务喵应用图标">
</p>

<h1 align="center">doudo · 任务喵</h1>

<p align="center">把待办收进一只桌面小猫。支持 macOS 和 Windows。</p>
<p align="center">
  <a href="https://github.com/LostsM86/doudo/releases">下载与版本</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#从源码构建">从源码构建</a>
</p>

## 安装

在 [GitHub Releases](https://github.com/LostsM86/doudo/releases) 的 **Assets** 中选择对应的安装包。首个 Release 发布前，可以使用下方的[源码构建命令](#从源码构建)。

| 平台 | 下载文件 | 打开方式 |
| --- | --- | --- |
| macOS 13+ · Apple Silicon / Intel | [PetTodo-macos-universal.zip](https://github.com/LostsM86/doudo/releases/latest/download/PetTodo-macos-universal.zip) | 解压后将 `任务喵.app` 拖入「应用程序」 |
| Windows · Intel / AMD 64 位 | [PetTodo-windows-x64.zip](https://github.com/LostsM86/doudo/releases/latest/download/PetTodo-windows-x64.zip) | 解压整个 ZIP，双击 `PetTodo.exe` |
| Windows · ARM64 | [PetTodo-windows-arm64.zip](https://github.com/LostsM86/doudo/releases/latest/download/PetTodo-windows-arm64.zip) | 解压整个 ZIP，双击 `PetTodo.exe` |

手动使用 Windows ZIP 时，请保留 `PetTodo.exe` 同目录的 DLL、`resources` 等文件。

### macOS 一键安装

首个 Release 发布后，在终端复制执行下面的命令。安装目标为 `~/Applications/任务喵.app`。

```bash
curl -fL --proto '=https' --proto-redir '=https' -o install-macos.sh https://github.com/LostsM86/doudo/releases/latest/download/install-macos.sh && /bin/bash install-macos.sh
```

安装完成后，从 Finder 打开应用。更新时先从菜单栏退出任务喵，再用下载的新版替换旧应用。

macOS 发行包使用临时签名，尚未经过 Apple 公证。若系统提示无法验证开发者，确认下载来自本仓库后，可按 [Apple 的说明](https://support.apple.com/102445)在「系统设置 → 隐私与安全性」中打开应用。

### Windows 一键安装

首个 Release 发布后，在 Windows PowerShell 中复制执行下面一整段。脚本自动选择 x64 或 ARM64，安装到 `%LOCALAPPDATA%\Programs\PetTodo`，并创建开始菜单快捷方式 **PetTodo**。

```powershell
& {
    $installer = Join-Path $env:TEMP 'install-windows.ps1'
    Invoke-WebRequest -UseBasicParsing -ErrorAction Stop -Uri 'https://github.com/LostsM86/doudo/releases/latest/download/install-windows.ps1' -OutFile $installer
    Unblock-File -LiteralPath $installer -ErrorAction Stop
    powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File $installer
}
```

Windows 发行包尚未签名。更新前先从系统托盘退出任务喵，移走旧的安装目录，再运行脚本。

## 快速开始

- **整理待办** — 按学习、工作和生活分类，添加子任务，拖动排序。未完成的待办留在「今日」，已完成的待办隔天按完成日期归入「历史」。
- **收起面板** — 点击右上角的「–」，待办面板会缩成桌面小猫。可以在面板底部将桌宠大小设为 75%、100% 或 150%。
- **设置提醒** — 在 macOS 菜单栏或 Windows 系统托盘可触发活动提醒。选择「喝口水」「10 分钟后再提醒」或「先不喝」都会收回桌宠，只有「喝口水」会增加计数。
- **导出周报** — 在面板生成周报预览，再导出为 Markdown。

## 数据与迁移

| 平台 | 待办、周报与设置 |
| --- | --- |
| macOS | `~/Library/Application Support/PetTodo/data.json` |
| Windows | `%APPDATA%\PetTodo\data.json` |

两端使用相同的 JSON 格式。迁移前退出两端应用并备份目标设备的 `data.json`，再将源文件复制到目标路径。复制会替换目标设备的整份数据。

## 从源码构建

在仓库根目录运行对应命令。

### macOS

需要 Xcode 命令行工具（`xcode-select --install`）。从源码一键构建并安装到 `~/Applications`：

```bash
./scripts/install-macos.sh --from-source
```

也可以执行 `./build.sh`，在 `dist/任务喵.app` 找到构建产物。

### Windows

在 Windows 上安装 Node.js 22.12 或更高版本后，可在 PowerShell 中从源码一键构建并安装：

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\install-windows.ps1 -FromSource
```

也可用本地 ZIP 安装。将以下示例中的文件名替换为与电脑匹配的架构：

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\install-windows.ps1 -Archive .\dist\PetTodo-windows-x64.zip
```

打包可在 macOS 或 Windows 上执行，ZIP 输出到 `dist/`。

```sh
npm ci
npm run build:windows -- x64
npm run build:windows -- arm64
```

在 Windows 可运行 `npm start` 启动开发版。分支推送和 PR 的 Windows 工作流也会上传免安装构建件。

## 开发与路线图

- [开发说明](docs/development.md)涵盖代码结构、桥接、验证和发布。
- [贡献指南](CONTRIBUTING.md)涵盖问题反馈与提交流程。
- [AGENTS.md](AGENTS.md)为代码代理列出仓库入口和维护约定。

桌面端当前将数据保存在本机。账号与同步服务已有独立实现，客户端登录与自动同步尚待接入。插件市场仍是项目方向。部署与 API 详见[账号与同步服务文档](services/sync/README.md)。
