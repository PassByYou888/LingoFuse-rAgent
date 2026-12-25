# LingoFuse-rAgent

> **Z-series open-source navigation**: this project is part of the Z-series open-source ecosystem. Project entry [github.com/PassByYou888/Z-AgentHub](https://github.com/PassByYou888/Z-AgentHub) · Capability and download overview [zpascal.net](https://zpascal.net/) · Desktop workbench [Z-Studio](https://zpascal.net/zstudio.html) · GitHub [@PassByYou888](https://github.com/PassByYou888) · Feedback [Issues](https://github.com/PassByYou888/LingoFuse-rAgent/issues)

> Chinese version: [readme_zh.md](readme_zh.md) | English version: [readme.md](readme.md)

Official **R** client for the unified **Z-AgentHub** LingoFuse JSON protocol. It connects to `ipc:z_agenthub` / `ZAgentHub` by default and exposes R functions for sessions, chat, tools, health checks, capability manifests and raw API calls.

- Language: R (verified with R 4.6.1)
- Transport: vendored LingoFuse R package (`lingofuse` 0.5.0)
- Protocol: Z-AgentHub 1.1.x (22 APIs / 21 tools)
- Dependencies: base R only — no jsonlite, testthat or other R packages

<!-- z-agenthub-language-fit-start -->

## R: analysis should end in a reproducible decision, not a folder of scripts

Analysts in BI, clinical research and market teams often inherit a folder of R scripts with names like final_v3.R. The point of this client is not faster typing; it is a reproducible path from a business question to a result someone can check.

### Analysis request: manual reality vs. reproducible loop

| Analysis request | Manual reality | R client + Hub |
| --- | --- | --- |
| Explore a new dataset | Scratch scripts and guesses | Agent proposes checks and plots |
| Choose a statistical test | Depends on who is asked | Tool runs chosen test |
| Deliver a conclusion | Copy numbers into slides | Session keeps code and output |

### From question to checkable answer

```mermaid
flowchart LR
    Question["Business question"] --> Hub["Z-AgentHub analysis plan"]
    Hub --> Tool["R tool provider"]
    Tool --> Clean["Clean and validate data"]
    Clean --> Model["Statistical test or model"]
    Model --> Chart["Chart and summary"]
    Chart --> Report["Reproducible report"]
    Report --> Analyst["Analyst reviews and decides"]
```

### Why R analysis is hard to hand over

- Tidyverse and package versions differ between projects, so a cleaning step that worked last quarter may fail today.
- Data cleaning, missing-value handling and model choice are spread across scripts with little documentation.
- Memory limits and slow big-data paths push analysts back to manual exports just to finish a report.

### What this client changes for the analyst

- Use base-R client and JSON codec with no extra package requirement; connect to the Hub and keep R functions as tools.
- Let Z-AgentHub plan the analysis sequence, call R for cleaning, tests and charts, and retain every step in the session.
- Review a conclusion together with the code, parameters and output that produced it, instead of a disconnected slide.

The Hub owns orchestration and session history; this repository supplies the R client, base-R codec, transport and probe. R remains the place where statistical choices are expressed.

---

## Architecture

```mermaid
flowchart LR
  App["R application"] --> Client["z_agenthub_client.R"]
  Client --> Opts["zh_options / token"]
  Client --> JSON["R/json.R base-R codec"]
  Client --> Transport["Transport list"]
  Transport --> Real["LingoFuse R transport"]
  Real --> Binding["Vendored lingofuse package"]
  Binding --> LF["LingoFuse IPC runtime"]
  LF --> Hub["Z-AgentHub"]
  Hub --> Caps["Sessions / chat / tools"]
  Client -. unit tests .-> Fake["Mock transport"]
```

This client uses the same endpoint and JSON envelopes as the official Pascal, C++, C#, TypeScript, Go, Rust, Java, Python, Ruby, Dart, Nim, Elixir, Julia, Zig and Kotlin clients. Multiple language clients can share one Hub and the same session store.

## Request flow

```mermaid
sequenceDiagram
    participant App as R application
    participant C as z_agenthub_client.R
    participant J as R/json.R
    participant T as LingoFuse transport
    participant L as LingoFuse runtime
    participant H as Z-AgentHub
    App->>C: zh_create_session(title, agent)
    C->>J: zh_to_json(payload + token)
    C->>T: call(api, payload_json, timeout_ms)
    T->>L: lf_call(app, api, JSON, timeout)
    L->>H: ipc:z_agenthub request
    H-->>L: JSON envelope ok/data/error
    L-->>T: response text
    T->>J: zh_from_json(response)
    J-->>C: parsed R list
    C->>C: check ok, unwrap data
    C-->>App: session list
```

## Connection lifecycle

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Connected: zh_connect or first call
    Connected --> Connected: zh_call_raw / zh_chat / sessions
    Connected --> Closed: zh_close (clear events, cleanup)
    Closed --> [*]
```

## Requirements

| Component | Requirement |
| --- | --- |
| R | 3.5+; verified with R 4.6.1 |
| Rtools | Required on Windows for source build |
| Runtime | LingoFuse runtime DLL on `PATH` |
| R packages | Base R only; no third-party packages |
| Target | Verified on Windows x64 |

`build.ps1` resolves `Rscript`, `R` and Rtools from parameters, environment or `PATH`. It compiles `vendor/lingofuse` in a temp staging library, copies the installed package into the ignored `build/r-lib`, and runs the protocol self-test. Building and unit tests do not load the runtime DLL; real IPC needs the directory containing `LingoFuse64.dll` on `PATH`.

## Build and test

```powershell
.\build.ps1
.\build.ps1 -Rscript "<R-home>\bin\x64\Rscript.exe" -Rtools "<rtools-home>"
.\build.ps1 -Clean
```

`-Clean` removes `build/` when possible and rebuilds both the vendored package and the test run. If `Rscript` and `R` are already on `PATH`, parameters can be omitted.

## Quick start

Add the repo-local library if the package was built with `build.ps1`:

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
reply <- zh_chat(client, "Summarize the current task", session_id = session$id)
cat(reply$answer, "\n")
zh_delete_session(client, session$id)
```

Enable token authentication when required:

```r
client <- zh_client(zh_options(token = "your-token"))
```

The client injects the configured token unless the request payload already contains a `token` field.

## Client API

| Capability | R API | Verified by |
| --- | --- | --- |
| Service discovery | `zh_service_info()` | Real IPC |
| Health check | `zh_health()` | Real IPC |
| Capability manifest | `zh_manifest()` | Real IPC |
| Tool catalog | `zh_tools()` | Real IPC |
| Create and list sessions | `zh_create_session()`, `zh_list_sessions()` | Real IPC |
| Read and delete session | `zh_get_session()`, `zh_delete_session()` | Shared session |
| Chat | `zh_chat()` | Unit tests |
| Raw API call | `zh_call_raw()` | Unit tests |
| Token auth | `zh_options(token = ...)` | Unit tests |
| Error model | `z_agenthub_api_error` | Unit tests |

Business responses must contain a boolean `ok` field; `data` is unwrapped. `service_info` returns the service object directly. Failures raise an R condition of class `z_agenthub_api_error` with `api`, `code`, `status` and `payload` fields.

Common error codes: `INVALID_RESPONSE`, `API_ERROR`, `CONNECT_FAILED`, `CALL_FAILED`, `CALL_TIMEOUT`.

## Transport abstraction and modules

```mermaid
flowchart TD
  Client["z_agenthub_client.R"] --> CallRaw["zh_call_raw"]
  CallRaw --> Transport["transport$call"]
  Transport --> LF["LingoFuse transport"]
  LF --> Package["lingofuse R package"]
  Package --> Runtime["LingoFuse runtime DLL"]
  Client --> Decode["ok/data validation + helpers"]
  Client --> JSON["R/json.R codec"]
```

| Module | Responsibility |
| --- | --- |
| `R/z_agenthub_client.R` | Client, transport, errors and helpers |
| `R/json.R` | Base-R JSON encoder and decoder |
| `R/z_agenthub_probe.R` | Interop probe CLI |
| `vendor/lingofuse/` | Vendored upstream R binding |
| `tests/protocol_selftest.R` | Runtime-free protocol self-test |

## Probe

```powershell
Rscript R/z_agenthub_probe.R --title "R Probe" --keep-session
Rscript R/z_agenthub_probe.R --session sess_xxx --delete-session
```

Options: `--endpoint`, `--app`, `--token`, `--timeout`, `--session`, `--title`, `--keep-session`, `--delete-session`, `--chat`, `--help`.

Environment defaults: `Z_AGENTHUB_ENDPOINT`, `Z_AGENTHUB_APP`, `Z_AGENTHUB_TOKEN`, `Z_AGENTHUB_SESSION`. Set `LINGOFUSE_RUNTIME` to the runtime directory or ensure it is on `PATH` before running the real IPC probe. The probe adds `build/r-lib` to `.libPaths()` when present, suppresses runtime console output, and prints one compact JSON line with `service`, `version`, `apis_count`, `health_ok`, `manifest_kind`, `tools_count`, `session_id`, `session_ok`, `list_count`, `list_contains_session`, `roundtrip` and related fields.

## Interoperability validation

- 10 base-R protocol self-tests passed with the mock transport.
- Real IPC to Z-AgentHub 1.1.1: 22 APIs, 21 tools, `health_ok = true`.
- Probe session `sess_b7a3bed11c47` completed create, read, list and delete.
- Shared session `sess_04b55ca424f1`: R created and kept it, Go joined and read it, then R read and deleted it.

Official clients cover Pascal v1/v3, C++, C#/.NET, TypeScript, Go, Rust, Java, Python, Ruby, Dart, Nim, Elixir, Julia, Zig, Kotlin and R.

## Layout

```text
LingoFuse-rAgent/
├─ build.ps1                       Build and self-test script
├─ R/z_agenthub_client.R           Client and LingoFuse transport
├─ R/json.R                        Base-R JSON codec
├─ R/z_agenthub_probe.R            Interop probe CLI
├─ vendor/lingofuse/               Vendored upstream R package
├─ tests/protocol_selftest.R       Protocol self-test
├─ README.md / README_zh.md        Documentation
├─ THIRD_PARTY_NOTICES.md          Third-party notices
└─ LICENSE                         MIT License
```

## License

MIT. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Licensing and legal risk self-assessment checklist

> This checklist is an engineering self-assessment. It is not legal advice and does not warrant clean title; read the root `LICENSE`, `THIRD_PARTY_NOTICES.md` and `LICENSES/` before use or distribution.

- **Root license**: MIT (see the root `LICENSE`); third-party components (if any) retain their own licenses.
- **Source redistribution**: keep the root `LICENSE`, copyright notices, source-file headers and third-party license notices; when modifying third-party files, keep the original notices and state the changes.
- **Binary and model distribution**: ship this repository's license and third-party notices with the package; if Release assets contain third-party libraries or models, attach their full license texts and attribution as required upstream.
- **Commercial / closed-source distribution**: you may use the original parts after retaining the copyright and license notices; if GPL/LGPL/proprietary third-party files are included, check their obligations item by item and replace them or obtain a license first.
- **Patents and standards**: where codecs, algorithms, models or industry standards are involved, the repository license grants no patent license; perform your own FTO / patent assessment before commercial distribution.
- **No warranty**: the software is provided "as is", without warranties of merchantability, fitness for a particular purpose or non-infringement; use at your own risk.
- **Conclusion**: if you cannot accept any residual risk above, replace the relevant components, obtain a license, or stop using or distributing the project.
