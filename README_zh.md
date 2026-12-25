# LingoFuse-rAgent

> **Z 系开源项目导航**：本项目属于 Z 系开源生态。项目入口 [github.com/PassByYou888/Z-AgentHub](https://github.com/PassByYou888/Z-AgentHub) · 能力与下载总览 [zpascal.net](https://zpascal.net/) · 桌面工作台 [Z-Studio](https://zpascal.net/zstudio.html) · 开源主页 [GitHub @PassByYou888](https://github.com/PassByYou888) · 问题反馈 [Issues](https://github.com/PassByYou888/LingoFuse-rAgent/issues)

> 中文版：[readme_zh.md](readme_zh.md) | English version: [readme.md](readme.md)

统一的 **Z-AgentHub** LingoFuse JSON 协议的官方 **R** 客户端。默认连接 `ipc:z_agenthub` / `ZAgentHub`，提供会话、对话、工具、健康检查、能力清单和原始 API 调用的 R 函数。

- 语言：R（已用 R 4.6.1 验证）
- 传输：内置 LingoFuse R 包（`lingofuse` 0.5.0）
- 协议：Z-AgentHub 1.1.x（22 个 API / 21 个工具）
- 依赖：仅 base R，不需要 jsonlite、testthat 或其他 R 包

<!-- z-agenthub-language-fit-start -->

## R：分析不该止于一份讲不清的脚本文件夹

BI、临床研究和市场团队的分析师，经常接手一堆名字叫 final_v3.R 的脚本。这个客户端的意义不是打字更快，而是让业务问题走到可核对结论的路径可复现。

### 分析请求：手工现实与可复现闭环

| 分析请求 | 手工现实 | R 客户端加 Hub |
| --- | --- | --- |
| 探索新数据集 | 临时脚本加猜测 | Agent 提出检查与图表 |
| 选择统计检验 | 看当时问的是谁 | 工具执行选定检验 |
| 交付结论 | 把数字拷进幻灯片 | 会话保留代码与输出 |

### 从问题到可核对的答案

```mermaid
flowchart LR
    Question["业务问题"] --> Hub["Z-AgentHub 分析计划"]
    Hub --> Tool["R 工具提供者"]
    Tool --> Clean["清洗并校验数据"]
    Clean --> Model["统计检验或模型"]
    Model --> Chart["图表与摘要"]
    Chart --> Report["可复现报告"]
    Report --> Analyst["分析师核对后决策"]
```

### R 分析为什么难交接

- 不同项目的 tidyverse 和包版本不同，上一季度能跑的清洗步骤，今天可能直接报错。
- 数据清洗、缺失值处理和模型选择散在各个脚本里，文档很少。
- 内存限制和大数据路径慢，分析师为了交报告又退回手工导出。

### 这个客户端给分析师改变什么

- 使用不依赖额外包的 base-R 客户端和 JSON 编解码器连接 Hub，把 R 函数继续作为工具。
- 由 Z-AgentHub 规划分析顺序，调用 R 做清洗、检验和图表，并把每一步留在会话里。
- 把结论和产生它的代码、参数、输出一起评审，而不是只看一张脱节的幻灯片。

编排和会话历史归 Hub；本仓库提供 R 客户端、base-R 编解码器、传输和探针。统计选择仍然由 R 表达。

---

## 架构图

```mermaid
flowchart LR
  App["R 应用"] --> Client["z_agenthub_client.R"]
  Client --> Opts["zh_options / token"]
  Client --> JSON["R/json.R 纯 R 编解码"]
  Client --> Transport["Transport 列表"]
  Transport --> Real["LingoFuse R 传输层"]
  Real --> Binding["内置 lingofuse 包"]
  Binding --> LF["LingoFuse IPC 运行时"]
  LF --> Hub["Z-AgentHub"]
  Hub --> Caps["会话 / 对话 / 工具"]
  Client -. 单元测试 .-> Fake["Mock 传输层"]
```

本客户端与官方 Pascal、C++、C#、TypeScript、Go、Rust、Java、Python、Ruby、Dart、Nim、Elixir、Julia、Zig、Kotlin 客户端使用同一端点和 JSON 信封。多个语言客户端可以共享一个 Hub 与同一会话存储。

## 请求流程

```mermaid
sequenceDiagram
    participant App as R 应用
    participant C as z_agenthub_client.R
    participant J as R/json.R
    participant T as LingoFuse 传输层
    participant L as LingoFuse 运行时
    participant H as Z-AgentHub
    App->>C: zh_create_session(title, agent)
    C->>J: zh_to_json(payload + token)
    C->>T: call(api, payload_json, timeout_ms)
    T->>L: lf_call(app, api, JSON, timeout)
    L->>H: ipc:z_agenthub 请求
    H-->>L: JSON 信封 ok/data/error
    L-->>T: 响应文本
    T->>J: zh_from_json(response)
    J-->>C: 解析后的 R 列表
    C->>C: 检查 ok 并解包 data
    C-->>App: session 列表
```

## 连接生命周期

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Connected: zh_connect 或首次调用
    Connected --> Connected: zh_call_raw / zh_chat / 会话接口
    Connected --> Closed: zh_close（清理事件与运行时）
    Closed --> [*]
```

## 环境要求

| 组件 | 要求 |
| --- | --- |
| R | 3.5+；已用 R 4.6.1 验证 |
| Rtools | Windows 下源码构建需要 |
| 运行时 | `PATH` 中有 LingoFuse 运行时 DLL |
| R 依赖 | 仅 base R，无第三方包 |
| 目标平台 | 已在 Windows x64 验证 |

`build.ps1` 会从参数、环境变量或 `PATH` 查找 `Rscript`、`R` 和 Rtools，在临时 staging 库中编译 `vendor/lingofuse`，把安装好的包复制到被忽略的 `build/r-lib`，并运行协议自测。构建和单元测试不需要加载运行时 DLL；真实 IPC 需要把含 `LingoFuse64.dll` 的目录加入 `PATH`。

## 构建与测试

```powershell
.\build.ps1
.\build.ps1 -Rscript "<R-home>\bin\x64\Rscript.exe" -Rtools "<rtools-home>"
.\build.ps1 -Clean
```

`-Clean` 会尽量清空 `build/` 后重新构建内置包并执行测试。如果 `Rscript` 与 `R` 已在 `PATH` 中，可以省略参数。

## 快速开始

如果用 `build.ps1` 构建了仓库内库，先把它加入库路径：

```r
.libPaths(c("build/r-lib", .libPaths()))
source("R/json.R")
source("R/z_agenthub_client.R")

client <- zh_client(zh_options(
  endpoint = "ipc:z_agenthub",
  app_name = "ZAgentHub",
  timeout_ms = 10000,
  token = ""
))
on.exit(zh_close(client), add = TRUE)

zh_connect(client)
info <- zh_service_info(client)
cat(info$name, info$version, "\n")

session <- zh_create_session(client, title = "r demo", agent = "default")
reply <- zh_chat(client, "总结当前任务", session_id = session$id)
cat(reply$answer, "\n")
zh_delete_session(client, session$id)
```

需要令牌鉴权时：

```r
client <- zh_client(zh_options(token = "your-token"))
```

客户端会自动注入配置的 token；如果请求 payload 里已经有 `token` 字段，则保留调用方传入的值。

## 客户端 API

| 能力 | R API | 验证方式 |
| --- | --- | --- |
| 服务发现 | `zh_service_info()` | 真实 IPC |
| 健康检查 | `zh_health()` | 真实 IPC |
| 能力清单 | `zh_manifest()` | 真实 IPC |
| 工具目录 | `zh_tools()` | 真实 IPC |
| 创建与列会话 | `zh_create_session()`、`zh_list_sessions()` | 真实 IPC |
| 读取与删会话 | `zh_get_session()`、`zh_delete_session()` | 共享会话 |
| 对话 | `zh_chat()` | 单元测试 |
| 原始 API 调用 | `zh_call_raw()` | 单元测试 |
| 令牌鉴权 | `zh_options(token = ...)` | 单元测试 |
| 错误模型 | `z_agenthub_api_error` | 单元测试 |

业务响应必须包含布尔字段 `ok`；`data` 会被解包。`service_info` 直接返回服务对象。失败时抛出 R 条件对象 `z_agenthub_api_error`，包含 `api`、`code`、`status`、`payload` 字段。

常见错误码：`INVALID_RESPONSE`、`API_ERROR`、`CONNECT_FAILED`、`CALL_FAILED`、`CALL_TIMEOUT`。

## 传输抽象与模块

```mermaid
flowchart TD
  Client["z_agenthub_client.R"] --> CallRaw["zh_call_raw"]
  CallRaw --> Transport["transport$call"]
  Transport --> LF["LingoFuse 传输层"]
  LF --> Package["lingofuse R 包"]
  Package --> Runtime["LingoFuse 运行时 DLL"]
  Client --> Decode["ok/data 校验与辅助函数"]
  Client --> JSON["R/json.R 编解码"]
```

| 模块 | 职责 |
| --- | --- |
| `R/z_agenthub_client.R` | 客户端、传输层、错误与辅助函数 |
| `R/json.R` | 纯 R 的 JSON 编解码器 |
| `R/z_agenthub_probe.R` | 互通性探针命令行 |
| `vendor/lingofuse/` | 内置的上游 R 绑定 |
| `tests/protocol_selftest.R` | 不依赖运行时的协议自测 |

## 探针

```powershell
Rscript R/z_agenthub_probe.R --title "R Probe" --keep-session
Rscript R/z_agenthub_probe.R --session sess_xxx --delete-session
```

参数：`--endpoint`、`--app`、`--token`、`--timeout`、`--session`、`--title`、`--keep-session`、`--delete-session`、`--chat`、`--help`。

环境变量默认值：`Z_AGENTHUB_ENDPOINT`、`Z_AGENTHUB_APP`、`Z_AGENTHUB_TOKEN`、`Z_AGENTHUB_SESSION`。真实 IPC 探针运行前，请把 `LINGOFUSE_RUNTIME` 设置为运行时目录，或确保该目录在 `PATH` 中。探针会自动把 `build/r-lib` 加入 `.libPaths()`（存在时），关闭运行时控制台输出，并打印一行紧凑 JSON，包含 `service`、`version`、`apis_count`、`health_ok`、`manifest_kind`、`tools_count`、`session_id`、`session_ok`、`list_count`、`list_contains_session`、`roundtrip` 等字段。

## 互通性验证

- 10 项纯 R 协议自测使用 Mock 传输层全部通过。
- 真实 IPC 连接 Z-AgentHub 1.1.1：22 个 API、21 个工具、`health_ok = true`。
- 探针会话 `sess_b7a3bed11c47` 完成创建、读取、列出和删除。
- 共享会话 `sess_04b55ca424f1`：R 创建并保留，Go 加入并读取，随后 R 读取并删除。

官方客户端已覆盖 Pascal v1/v3、C++、C#/.NET、TypeScript、Go、Rust、Java、Python、Ruby、Dart、Nim、Elixir、Julia、Zig、Kotlin 与 R。

## 目录结构

```text
LingoFuse-rAgent/
├─ build.ps1                       构建与自测脚本
├─ R/z_agenthub_client.R           客户端与 LingoFuse 传输层
├─ R/json.R                        纯 R 的 JSON 编解码器
├─ R/z_agenthub_probe.R            互通性探针命令行
├─ vendor/lingofuse/               内置上游 R 包
├─ tests/protocol_selftest.R       协议自测
├─ README.md / README_zh.md        文档
├─ THIRD_PARTY_NOTICES.md          第三方声明
└─ LICENSE                         MIT 许可证
```

## 许可证

MIT。参见 [LICENSE](LICENSE) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
