# Playbook

[English](README.md) · **简体中文** · [使用与迁移指南](docs/native-guide.zh-CN.md) · [架构与实测](docs/native-architecture.md)

Playbook 是一间可以离线写作的角色扮演工作室。把角色、世界书和故事分支放在一起，决定下一句由谁来说。需要模型帮忙时，可以先展开提示词，看看哪些线索会随请求发出。

Windows 桌面版以 Rust 编写，使用 [GPUI Liquid Glass](https://github.com/tylevnovik/gpui-liquid-glass) 和 Direct3D 11。窗口、编辑器、模型客户端、提示词、导入导出和 SQLite 存储均在本机运行。Android 和 Web 继续使用 [Flutter 客户端](docs/flutter.md)。

![Playbook 书桌，雾港、角色与世界书](docs/native/desk.png)

## 从一封信开始

1. 下载并解压 [Playbook-Native-Windows-x64.zip](https://github.com/tylevnovik/playbook/releases/latest/download/Playbook-Native-Windows-x64.zip)，双击 `playbook.exe`。点书桌上的「与林夜对话」，带着雾港夜钟和档案员的开场白开始写作。无需模型密钥。
2. 输入 `/dm 一封盖着明日邮戳的信落在桌上。`，点「仅记录」。用 `/as 林夜 别拆。` 切换到角色的口吻。
3. 把「城里所有的钟都慢了十二分钟」记进「故事状态」，然后输入下一句。展开「提示词预览」，检查线索、历史和剩余预算。
4. 想试另一种发展时，从消息菜单新建分支，也可以选中一句话再改写或续写。按 F1 打开内置指南，Ctrl + K 搜索所有会话和设定。

点会话标题栏的图片按钮「背景与立绘」，可以预览内置的雾港、换成自己的图片或关掉背景与立绘。

![夜间写作，角色立绘、故事背景与状态面板](docs/native/scene.png)

## 一段故事里可以做什么

| 场景 | 功能 |
| --- | --- |
| 设置舞台 | 空白会话、多人群聊、发言队列、玩家身份、旁白、角色卡、开场白和示例对话 |
| 延续设定 | 世界书的关键词、排除词、扫描深度、概率、延迟、保留及冷却。可按角色、地点、事件、关系、禁忌和风格记录状态 |
| 修改剧情 | Markdown、手动编辑、选区改写、同级回复对比、主线标记、历史定位和按会话保存的本机草稿 |
| 检查上下文 | 实时预览、摘要、提示词预设、正则替换、带变量的快捷回复、分角色和轮次的用量估算 |
| 整理资料 | 背景、立绘、附件和大图浏览。从文本或聊天中提取角色与世界书，逐项审核后导入 |
| 交换文件 | Playbook 备份与会话、SillyTavern 角色卡 PNG / JSON、World Info、JSONL、Group 与预设。要保留完整分支树请选择 Playbook JSON |

在「设置 → 模型服务」添加 OpenAI 兼容接口、Anthropic Messages 或 Gemini，也可修改内置配置。支持本机回环服务、流式生成、停止和重试、采样预设以及按会话选模型。远程服务要求 HTTPS 和密钥。测试连接会发送一次生成请求，可能消耗额度。返回的工具调用只作展示。

## 迁移旧版资料

默认资料库是 `%LOCALAPPDATA%\Playbook\Native` 下的 `playbook-native.sqlite3`，首次启动不会自动读取旧版资料。优先从旧版导出完整 JSON，在「设置 → 数据管理」导入并核对数量。也能从旧版 `playbook.db` 和 `shared_preferences.json` 迁移。[迁移、备份和回滚步骤](docs/native-guide.zh-CN.md)

恢复或清空资料库前会创建本机副本。原生版导出的可移植备份排除 API 密钥与未发送草稿。密钥由当前 Windows 账户的 DPAPI 保护。聊天、图片和导出的资料为明文，旧备份可能包含凭据。

## 从源码运行

需要 Windows x64、Rustup、MSVC C++ 生成工具和含 `fxc.exe` 的 Windows SDK。仓库的 `rust-toolchain.toml` 与 `Cargo.lock` 固定工具链和依赖。首次构建需要下载依赖。

```powershell
git clone https://github.com/tylevnovik/playbook.git
Set-Location playbook
.\run-playbook.ps1
```

```powershell
# 用独立资料目录开发
.\run-playbook.ps1 -DebugBuild -DataDir "$env:TEMP\Playbook-Trial"

# 格式、Clippy、测试、临时库自检
.\scripts\verify-windows.ps1

# 在交互式桌面上追加默认渲染与实色回退的窗口测试
.\scripts\verify-windows.ps1 -Replay -Solid

# 创建、解压并验证便携包，打包工具需要 Python 3.11+
python scripts/package-windows.py
```

产物位于 `dist\Playbook-Native-Windows-x64`，旁边是 ZIP 和 SHA-256 校验文件。分发包未签名，运行时无需安装编译工具。原生界面主要在 [playbook-desktop](crates/playbook-desktop/src/main.rs)，独立逻辑库在 [playbook-core](crates/playbook-core/src/lib.rs)。[架构、性能条件与测试边界](docs/native-architecture.md)

## 许可

项目采用 [MIT 许可证](LICENSE)。分发包内附第三方依赖清单及许可文件。
