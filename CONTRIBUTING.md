# 贡献指南

在 Apple Silicon Mac 上安装 Xcode 命令行工具，然后在仓库根目录执行：

```bash
./scripts/check.sh
open 'dist/任务喵.app'
```

1. 通过[开发说明](docs/development.md)定位入口。目录重排和行为修改尽量分别提交，方便比较。
2. 应用、资源或打包改动使用 `./scripts/check.sh` 验证。改动界面交互时，按开发说明选择相关的手动检查。
3. 提交 PR 时写明改动影响和实际验证结果。反馈待办或提醒问题时，请提供系统版本、复现步骤和脱敏后的示例。
