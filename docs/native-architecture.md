# Windows 原生版架构与性能

[中文首页](../README.zh-CN.md) · [使用与迁移指南](native-guide.zh-CN.md) · [English guide](native-guide.md)

Windows 桌面程序由一个 Rust 工作区构建。应用进程直接负责渲染、存储和出站模型请求，无需本地 Web 服务、浏览器、Flutter 引擎或 Dart 桥接。模型推理由用户选择的本地或远程服务提供。两个客户端独立构建，2.0.0 在同一个发布标签下分发。

## 模块边界

| 模块 | 输入与输出 | 主要实现 |
| --- | --- | --- |
| 桌面外壳 | 窗口、键盘与输入法事件 → 页面、表单、焦点和提示 | [main.rs](../crates/playbook-desktop/src/main.rs)、[shell.rs](../crates/playbook-desktop/src/shell.rs)、[editor.rs](../crates/playbook-desktop/src/editor.rs) |
| 资料库 | 角色、世界书、会话与素材 → 分页列表、搜索和图片预览 | [catalog.rs](../crates/playbook-desktop/src/catalog.rs)、[pager.rs](../crates/playbook-desktop/src/pager.rs)、[search.rs](../crates/playbook-core/src/search.rs) |
| 写作 | 选中分支、草稿、当前发言人 → 消息、预览、流式结果和备选分支 | [chat.rs](../crates/playbook-desktop/src/chat.rs)、[generation.rs](../crates/playbook-desktop/src/generation.rs)、[model.rs](../crates/playbook-core/src/model.rs) |
| 语境 | 消息引用、角色、状态和规则 → 按顺序排列的提示块与用量估算 | [prompt.rs](../crates/playbook-core/src/prompt.rs)、[lore.rs](../crates/playbook-core/src/lore.rs)、[text.rs](../crates/playbook-core/src/text.rs) |
| 模型服务 | 提示块与模型参数 → HTTP 请求、事件、错误和可审核的结构化结果 | [wire.rs](../crates/playbook-core/src/wire.rs)、[client.rs](../crates/playbook-core/src/client.rs)、[stream.rs](../crates/playbook-core/src/stream.rs)、[response.rs](../crates/playbook-core/src/response.rs) |
| 持久化 | 会话增量或资料快照 → SQLite 事务与本机备份 | [writer.rs](../crates/playbook-core/src/writer.rs)、[database.rs](../crates/playbook-core/src/database.rs)、[secrets.rs](../crates/playbook-core/src/secrets.rs) |
| 文件交换 | 旧版与第三方文件 → 校验、重建关联和本机数据 | [backup.rs](../crates/playbook-core/src/backup.rs)、[card.rs](../crates/playbook-core/src/card.rs)、[session.rs](../crates/playbook-core/src/session.rs)、[world_file.rs](../crates/playbook-core/src/world_file.rs) |

`playbook-core` 不依赖 GPUI。`playbook-desktop` 从 [gpui-liquid-glass 的同一提交](https://github.com/tylevnovik/gpui-liquid-glass/commit/d88e73e0a045a394570ee2d20610269c8d9faa45) 引入控件和 D3D11 渲染器。控件依赖关闭默认功能，根工作区修补渲染器来源。更新时一起改两个清单和锁文件，避免两套渲染器共存。表单使用可固定标题与跟踪滚动的 Sheet。插画、角色肖像与图标来自 [SVG 源文件](../crates/playbook-desktop/art)，构建时嵌入 EXE。

## 一条消息如何生成

1. 输入框处理正在组字的输入法与发送快捷键。解析玩家、旁白或角色身份，连同当前消息 ID 和附件生成待发送的消息。「仅记录」直接写本地。模型生成先校验配置并组装请求，预检失败保留草稿。
2. 预览和生成调用同一个 `Library::prompt`。从上下文上限扣除最长回复，优先保留系统指令、摘要、启用的故事状态、最后一条消息及本次任务。必要部分超限时报告缺口。模板单次替换，宏展开与正则替换控制输出大小。
3. 只在当前分支中匹配角色及会话关联的世界书。相同深度复用文本窗口，最多做三轮关联匹配。延迟、保留和冷却由当前分支历史重算，重复打开预览不会推进计时器。先回看近期消息，只有能够确定更早的记录不再影响计时才停止。无法确定时扩大窗口，必要时从第一条重放。
4. 按优先级加入最多 12 条、合计不超过约 1,200 tokens 的设定。将剩余空间留给从近往远连续截取的历史，恢复时间顺序，并按词条位置放在历史的前后。预览显示实际纳入的块、略去条数和不同估算器的差异。供应商协议会对角色和字段做适配，统计值只作估计。
5. Tokio 共享两条工作线程，本地回环与远程连接池分开。回环直连，远程要求 HTTPS 和密钥，不自动跟随重定向。解码普通 JSON 或 SSE，处理跨块 UTF-8 和事件边界。窗口约每 28 毫秒合并流式更新，只重新测量正在增长的列表项。
6. 请求按会话和取消令牌归属。中途停止或断流时保留已发送的消息，不把半条回复写进分支。切换会话后，结果回到原会话。选区改写与续写生成同级版本。生成摘要期间若切换分支或手改了摘要，保留现有内容并允许重试。模型返回的工具调用只展示。设定提取需要审核后才入库。

## 数据与恢复

路径优先级从高到低是 `--data-dir`、`PLAYBOOK_HOME`、`%LOCALAPPDATA%\Playbook\Native`。同一目录只允许一个写入者。`playbook-native.sqlite3` 使用应用标识与 `user_version=3`，在事务中升级旧版原生库。

| 表 | 保存方式 |
| --- | --- |
| `books` | 角色、世界书和词条。修改资料目录时整体保存 |
| `rooms`、`messages` | 会话、状态和所选节点与消息分表。每条消息按 ID 唯一，另有会话与序号联合索引。常规追加、编辑、设主线或删分支只写受影响的消息行 |
| `local_drafts` | 每个会话的草稿、附件和发言人。停止输入约 470 毫秒后、切换会话或关闭时提交。发送与消费草稿在同一事务中完成 |
| `preferences`、`credentials` | 偏好不含密钥。凭据单独用 Windows DPAPI 处理。导入无密钥配置时，只有配置 ID、协议和服务地址都匹配才沿用本机密钥 |
| `media_data` | 素材正文与偏好分开，使用共享引用识别未变更的素材，改主题时无需重写图片 |

后台写线程使用容量为 32 的有界队列。事务失败后阻止后续增量掩盖前面的失败，界面提供重试，使用当前内存快照重建一致状态。关闭前等待排队写入。生成完成后可滚动写入单会话 JSON，备份失败与数据库事务失败分开报告。清库或整体恢复前创建并校验单独的 SQLite 副本。

旧版 Playbook v1/v2 JSON 以表为单位交换，原生扩展保存分支选择、角色卡扩展等字段。可分别读取旧版 SQLite 和 Flutter 偏好。导入单个会话会重映射标识及父子关系。导入完整资料库会校验重复 ID、缺失父节点、跨会话引用和循环。SQLite 旧库以只读方式打开。对于没有开启 SQLite 外键级联的旧版，删除会话等操作可能留下未关联的行。[旧版恢复预览](../crates/playbook-core/src/backup/legacy.rs) 仅处理表结构齐全的 Flutter v2 导出及相应旧库，按类型统计失去归属的记录。用户确认跳过后才写入目标库。原生备份、一般导入 API 和仍存在的会话内部的父子校验保持严格。原生可移植 JSON 不含密钥与未发送草稿，普通故事内容与媒体没有加密。具体恢复顺序见[迁移指南](native-guide.zh-CN.md)。

## 本机基准

```powershell
cargo run --locked -p playbook-core --release --example benchmark -- 10000 300
cargo run --locked -p playbook-core --release --example benchmark -- 100000 1000
```

2026-12-26，Windows x64，Ryzen 7 7800X3D，Rust 1.101.0。使用[独立基准程序](../crates/playbook-core/examples/benchmark.rs)，单分支合成中英文消息，正文分别为 1,408,890 和 14,188,890 字节。每项预热一次，表内是毫秒中位数，括号中是 P95。样本数较小时 P95 会取到最大值。测量不含界面绘制和网络时间。

| 操作 | 轮数 | 1 万消息、300 词条 | 10 万消息、1,000 词条 |
| --- | ---: | ---: | ---: |
| 遍历当前分支并累计正文字节 | 31 | 0.006 (0.006) | 0.124 (0.416) |
| 全量搜索无结果短语 | 21 | 0.167 (0.178) | 9.055 (10.833) |
| 搜索前 60 个结果 | 31 | 0.058 (0.071) | 0.171 (0.206) |
| 普通世界书匹配 | 21 | 0.291 (0.336) | 0.911 (1.149) |
| 含延迟、冷却的世界书匹配 | 5 | 0.743 (0.895) | 2.198 (2.309) |
| 常驻词条触发周期，零保留 | 7 | 0.553 (0.568) | 1.680 (1.697) |
| 每轮命中同一关键词，零保留 | 7 | 1.862 (2.038) | 7.138 (8.480) |
| 构造 16K 上下文，预留 2,048 tokens | 21 | 0.593 (0.743) | 1.198 (1.401) |
| 追加 1 条后重建整条分支索引 | 11 | 3.693 (5.295) | 62.586 (157.434) |
| 已有索引时内存追加 100 条 | 31 | 0.109 (0.173) | 0.188 (0.454) |
| 统计整条分支 | 21 | 2.369 (2.470) | 38.724 (53.654) |
| SQLite 载入与完整性校验 | 7 | 22.602 (27.031) | 237.757 (247.489) |
| WAL 追加一条并提交 | 31 | 2.089 (2.251) | 2.087 (2.246) |
| WAL 修改中间一条并提交 | 31 | 2.083 (2.108) | 2.083 (2.106) |
| 存偏好，含 8 MiB 未改动模拟素材 | 31 | 2.095 (2.251) | 2.097 (2.252) |
| 追加并完整重写该会话的滚动备份 | 7 | 21.869 (26.140) | 166.709 (185.546) |

两项周期测试把同一词条设为冷却 5 轮、保留 0 轮。一项使用常驻条件，另一项用每条消息都带的“海风”。前者可以根据轮次直接求出是否激活。后者只有在能排除其他词条联动且满足匹配条件时才单独扫描这个词。测试将 4,096 组周期与间隔组合、640 组含交叉触发的模拟历史和从第一条开始的逐轮计算逐项核对。

追加测试分为每次写一条后重建索引、沿已有索引连续写一百条两种工作量。常规编辑使用增量写入。滚动备份包含序列化整个会话与写入 JSON 的时间。

开发期间，同一份 1 万条夹具的计时规则匹配从逐轮重放的 593.758 毫秒降到首次窗口优化后的 1.403 毫秒。复用父子索引并去掉重复遍历后，10 万条重载与校验从 881.164 毫秒降到 324.518 毫秒。两组历史对照都是 Rust 实现内部的测量，机器负载会影响绝对数值。表格记录后续复测，没有测量旧 Flutter 客户端的速度。

### 适用边界

- 启动时载入整份资料库和消息索引。切换分支、追加消息和虚拟列表利用这些索引。内存占用仍随消息及媒体增长。资料库每页渲染 24 项，全局搜索读取整份资料。
- 统计和完整备份的工作量仍随历史线性增长。数据库写入和自动备份共用后台线程，密集写入可能排队。导入、全量恢复与关闭时会等待一致性检查或写入完成。
- 回放和网络测试用临时目录与本机模拟端点，覆盖接口编码、取消和断流。原生文件选择器由系统提供，测试直接运行选择文件前后的同一组读写任务。没有用真实付费账户、用户资料或每种显卡与输入法做验收。

## 验证与交付

```powershell
cargo test --locked -p playbook-core
.\scripts\verify-windows.ps1 -Replay -Solid
python scripts/package-windows.py
```

[验证脚本](../scripts/verify-windows.ps1) 执行格式检查、Clippy、默认及全部功能测试、独立目录自检。加 `-Replay` 和 `-Solid` 后在交互桌面运行两种 [D3D11 回放](../crates/playbook-desktop/src/replay.rs)，图像保存在独立的 `build/verify-*` 目录。截图和事件注入仅在 `capture` 功能中编译。

安装了 Flutter 开发环境时，可另行执行 `flutter test --no-test-assets test/interop/native_exchange.dart`，从临时 Flutter 库出发，在 Rust 中读库、改动并导出，通过旧版仓库删除临时会话并核对残留记录数量，再由 Dart 导入并核对分支、群聊设置和凭据处理。见[互操作验证](flutter.md#check-exchanges-with-windows)。

[打包脚本](../scripts/package-windows.py) 使用 x64 MSVC 目标静态链接 CRT，检查 GUI 子系统、玻璃着色器、第三方许可、调试路径和运行时依赖。随后解压并在临时目录运行 `--self-test`，成功才放入 `dist`，并附 ZIP 的 SHA-256。`-Offline` 或 `--offline` 需要先缓存 Rust 工具链和依赖。

### 2.0.0 发布前本机验收记录

2026-12-26 在 Windows x64 上使用临时资料库和回环模拟服务完成以下检查。

| 检查 | 结果 |
| --- | --- |
| Rust 工作区 | 格式、Clippy 严格检查、默认功能 51 项、全功能 52 项通过。后者多一项延迟请求回归测试，两组不叠加计数 |
| 独立源码 | 从临时 Git 索引取出 69 个构建文件，与本地逐字节核对。在不含 Flutter 工程及参考仓库的目录里复用已缓存的构建依赖，全功能测试通过 |
| D3D11 窗口 | 玻璃模式和禁用 DirectComposition 的实色回退各完成 60 个画面。回放校验实际点击、输入后的状态和持久化，生成 90 张 2205 × 1428、30 张 1173 × 910 截图。截图供视觉复核，未做逐像素基线对比 |
| 客户端互操作 | `flutter analyze --no-pub` 无问题，`flutter test --no-pub --no-test-assets` 通过 73 项。独立的 Flutter → Rust → Flutter 测试通过，包含已删除会话的旧库残留场景 |
| 便携包 | 校验 ZIP 与 SHA-256、包内全部 12 个文件、PE 依赖和两份指南。解压到独立目录，使用含空格与中文的资料路径两次启动，均能响应窗口消息并正常退出 |
