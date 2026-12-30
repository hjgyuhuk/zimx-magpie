# TARGET_SPEC — zimx 实机规范

核验对象：zimx 0.1.0（Zig 编写的最小 coding agent），二进制 `~/.local/bin/zimx`（2026-12-28 构建）。
核验方式：二进制字符串 + 本机真实配置文件 + 2026-12-30 隔离沙箱 Magpie 端到端联调（网关接入、`own()` 切换、断开恢复、Skill/Instructions/MCP 落盘与 zimx 实机解析均经真实二进制复测；同日实测确认当前 zimx 二进制已支持 `type` 字段）。

## 1. 进程与安装

| 项 | 值 | 依据 |
| --- | --- | --- |
| bin | `zimx` | `zimx --help` |
| 版本 | `zimx 0.1.0 (sqlite 3.55.0)` | `zimx --version` |
| 配置目录 | `$XDG_CONFIG_HOME/zimx` 或 `$HOME/.config/zimx` | `zimx --help` 的 Config 段 |
| 数据目录 | `~/.zimx`（`zimx.db` + `sessions/`） | `config.json` 的 `data_dir` |
| 重启生效 | 是，启动时读 `config.json` | `zimx --help`：`Precedence: CLI args > Environment > config.json > defaults` |

## 2. 模型配置

文件：`~/.config/zimx/config.json`（JSON，首次运行生成 0600 模板）

实机样本（密钥已替换）：

```json
{
  "api_key": "",
  "base_url": "http://127.0.0.1:3425/v1",
  "model": "longcat/LongCat-2.6-Flash-Preview",
  "data_dir": "~/.zimx",
  "prompt_cache_key": true,
  "context_window": 500000,
  "compaction_threshold": 0.8
}
```

| 键 | 类型 | 用途 | Magpie 是否写 |
| --- | --- | --- | --- |
| `api_key` | string | 发给服务端的密钥 | 是（`gateway.key`） |
| `base_url` | string | OpenAI 兼容端点，**已含 `/v1`** | 是（`gateway.v1`） |
| `model` | string | 模型 id，形如 `<provider>/<model>` | 是（Magpie 写模型本体） |
| `data_dir` | string | 数据目录 | 否 |
| `prompt_cache_key` | bool | 是否带 prompt cache key | 否 |
| `context_window` | number | 上下文窗口 | 否 |
| `compaction_threshold` | number | 压缩阈值 (0,1] | 否 |

环境变量可覆盖全部键：`ZIMX_CONFIG_PATH`、`ZIMX_API_KEY`、`ZIMX_BASE_URL`、`ZIMX_MODEL`、`ZIMX_DATA_DIR`、`ZIMX_PROMPT_CACHE_KEY`、`ZIMX_CONTEXT_WINDOW`、`ZIMX_COMPACTION_THRESHOLD`。

**解析器严格约束（2026-12-30 实测）**：
- `config.json` 使用严格 JSON 解析：带 `//` 注释或出现上表以外的未知键均报 `zimx: configuration error in … (InvalidConfigJson)` 并拒绝启动。因此「用户注释保留」对 zimx 无意义，测试预置配置时也不得加入注释或未知字段。
- Magpie 写入 `api_key`、`base_url`、`model` 时不添加额外私有键，`context_window` 等其他合法键及数值类型原样保留，`disconnect` 后与初始文件逐字节一致。
- 路径优先级实测：默认 `$XDG_CONFIG_HOME/zimx/config.json` 或 `$HOME/.config/zimx/config.json`；设置 `ZIMX_CONFIG_PATH=/dir/config.json` 时，伴生的 `mcp.json` 从**同一目录**（`/dir/mcp.json`）读取，而非 `$XDG_CONFIG_HOME/zimx/`。
- Magpie 本机网关 key 实测：Magpie 传给 `connect()` 的 `input.gateway.key` 为 `"magpie-zimx"`（占位 key，非 `sk-` 前缀），落盘 `api_key` 即为该值；Magpie 给网关模型的选择器 id 带 `magpie/` 前缀（如 `magpie/testprov/m1`），而落盘到 `model` 的值是 `model.id`（如 `testprov/m1`）。
- 请求实测：zimx 将 `model` 字符串原样作为请求体 `model` 发往 `POST <base_url>/chat/completions`（带 `Authorization: Bearer <api_key>`，User-Agent 为 `zig/…`）。

结论：`base_url` 已带 `/v1`，`connect()` 用 `gateway.v1`；模型 id 无统一前缀，`agent.prefix` 不写。

## 3. 资源库落盘

`zimx --help` 原文：`Same dir: Optional AGENTS.md, skills/*/SKILL.md, and mcp.json`

| 资源 | 路径 | 形态 |
| --- | --- | --- |
| 指令 | `~/.config/zimx/AGENTS.md` | 单个 Markdown，启动时读；超长会截断并告警 |
| 技能 | `~/.config/zimx/skills/<name>/SKILL.md` | 每个技能一个目录，目录内必须有 `SKILL.md` |
| MCP | `~/.config/zimx/mcp.json` | JSON |

实机 `mcp.json` 样本（密钥已替换）：

```json
{
  "mcpServers": {
    "pith": { "command": "pith", "args": ["mcp"], "env": { "DO_NOT_TRACK": "1", "PITH_API_KEY": "…" } },
    "mcp-bridge": { "command": "mcp-bridge", "args": [], "env": { "DO_NOT_TRACK": "1" } },
    "magpie-web-search": { "command": "/Applications/magpie.app/Contents/MacOS/magpie", "args": ["mcp", "search"] }
  }
}
```

### 3.1 MCP 解析器的硬约束

顶层只接受 `mcpServers`，其他顶层字段报 `unknown top-level field`。

服务器条目字段白名单（来自二进制中的校验消息）：

| 字段 | 约束 |
| --- | --- |
| `command` | 非空字符串；与 `url` 互斥 |
| `args` | 字符串数组 |
| `env` | 字符串到字符串的对象 |
| `cwd` | 非空字符串 |
| `url` | 必须以 `http://` 或 `https://` 开头 |
| `headers` | 字符串到字符串的对象 |
| `timeout_ms` | 1–300000 的整数 |
| `disabled` | 布尔 |
| `type` | 字符串：`stdio` / `http` / `streamable-http` / `streamable_http`；`stdio` 需配 `command`，`http` 需配 `url` |

**`type` 已支持并严格校验（2026-12-30 当前本机二进制实测）。** 非法值报 `server '…'.type must be 'stdio', 'http', 'streamable-http', or 'streamable_http'`，非字符串报 `must be a string`，与连接字段不匹配时报 `has type 'http' but does not specify 'url'` 或 `has type 'stdio' but does not specify 'command'`。对照组未知字段 `zz_probe` 仍报 `has unknown field 'zz_probe'`。

兼容边界：**修复前的旧构建**不接受 `type`，报 `server '…' has unknown field 'type'` 并让整份 `mcp.json` 加载失败（含用户原有服务器）。

由于 Magpie 的 `claude` writer 对 stdio 和 HTTP 条目分别写 `type: "stdio"` 与 `type: "http"`，均符合上述校验，插件现已恢复声明 `library.mcp` 与 `mcpFormat: "claude"`（详见 `DECISION.md`）。

## 4. User-Agent

二进制中只有 `user-agent: zig/` 一处，即 `zig/<version>`。`agent.ua` 取 `["zig/"]`。

## 5. 键路径映射表

| Magpie 契约 | zimx 落点 |
| --- | --- |
| `agent.config` | `~/.config/zimx/config.json` |
| `agent.model` | `model` |
| `connect().base_url` | `base_url` ← `gateway.v1` |
| `connect().api_key` | `api_key` ← `gateway.key` |
| `library.instructions` | `~/.config/zimx/AGENTS.md` |
| `library.skills` | `~/.config/zimx/skills` |
| `library.mcp` | `~/.config/zimx/mcp.json` |
| `library.mcpFormat` | `claude`（`{"mcpServers": {…}}`） |
| `agent.ua` | `["zig/"]` |
| `agent.dir` | `~/.config/zimx` |
| `agent.notice` | 重启 zimx |
