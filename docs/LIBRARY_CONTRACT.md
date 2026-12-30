# LIBRARY_CONTRACT — Magpie Agent 插件契约

来源：<https://usemagpie.ai/docs/zh/plugins>（2026-12-26 抓取全文核对），并用本机 Magpie 二进制
`/Applications/magpie.app/Contents/MacOS/magpie` 的字符串交叉验证。

## 1. 声明方式

`package.json` 里写 `"magpie": { "agent": "./agent.js" }`，或单文件 `*.agent.js` / `*.agent.mjs`。
一个包可以同时是供应商、中间件、页面和 Agent。

不声明 `main` / `exports` 时，Magpie 不为该插件启动 Bun 宿主进程。

## 2. `agent` 导出字段

| 字段 | 含义 |
| --- | --- |
| `id` | Agent 页、用量和命令行用的 id：小写字母、数字、`.`、`_`、`-`。与内置 Agent 相同（`codex`、`claude` 等）会被拒绝 |
| `name` | 页面显示名，不写用 `id` |
| `config` | Magpie 修改的文件，展开 `~` 和 `$VAR`，不存在时新建 |
| `format` | `json` / `yaml` / `toml` / `env`，仅当文件名看不出格式时需要 |
| `model` | 文件里模型的键，JSON/YAML/TOML 用点分路径。**不写则只有连接开关、没有模型选择器**，且 `connect` 调用不带 `model` |
| `startup` | 新会话起始模型存在另一个文件时用它代替 `model`：`{ config, format, model, keys }` |
| `prefix` | 写在 Magpie 模型 id 前面的内容，如 `openai/` |
| `bin`、`dir` | PATH 上的命令和配置目录，用来判断 Agent 是否已安装 |
| `ua` | User-Agent 里的词，请求没带 key 时用来在用量里认出它 |
| `icon` | 图标名、`https://` 或 `data:` URL |
| `notice` | 换模型之后显示的提示 |
| `library` | 资源库映射，见第 4 节 |
| `launch` | 只从启动方式读网关的 Agent：`{ env, model, args, plain }` |
| `base` | 配置文件是 Magpie 自己的文件时，指向 Agent 自己的设置文件 |
| `merge` | 用于 `json` 的 `config`：这些键路径的对象由 `connect` 返回 Magpie 的成员，移除时只移除 Magpie 的 |
| `effort`、`wsl`、`aliases` | 推理强度栏、WSL 列出、命令行别名 |

## 3. `connect(input)`

返回要在模型旁边一起写入的其他键，按键路径给出值；可以是 async。

`input`：

| 键 | 内容 |
| --- | --- |
| `gateway` | `url`、`v1`（以 `/v1` 结尾）、`key`（该 Agent 自己的 key，请求按它的 id 计入用量） |
| `model` | `id`、`name`、`context`、`output`、`images`、`efforts`、`native_endpoints`（如 `["/v1/chat/completions"]`）、`pricing`（`prompt`、`completion`、`input_cache_read`、`input_cache_write`，十进制字符串；**不知道的就不给，绝不是空或 0**） |
| `models` | Magpie 给这个 Agent 的所有模型，格式同 `model` |
| `decisionModels` | 决策模型与路由组；每个有 `id`、`name`、`provider` 或 `group: true`、`endpoints`（如 `["/v1/systemone","/v1/decisions"]`）；没有时是 `[]` |
| `agent` | `id`、`config` |

## 4. `library`

| 键 | 含义 |
| --- | --- |
| `instructions` | 每次对话前读的 Markdown 文件；Magpie 写在两行标记之间，取消时剥离 |
| `mcp` | 该 Agent 的 MCP 服务器文件 |
| `mcpFormat` | 这个文件的写法跟哪个 Agent 一样 |
| `skills` | 放 `SKILL.md` 文件夹的目录 |

每项都可省略，`~` 和 `$VAR` 会展开。不写 `library` 时资源库不给任何东西；写了某一项但缺 `mcpFormat`，插件拒载。

### 4.1 `mcpFormat` 枚举（20 个）

```
alma  antigravity  claude  cline  codex  commandcode  copilot  crush  cursor
devin  freehand  gemini  goose  grok  hermes  kimi  omp  opencode  zed
```

`claude` 即 `{"mcpServers": {…}}`。

二进制中的校验消息与之对应：

```
agent.library.mcpFormat %q: one of %s
agent.library.mcpFormat names a format, but agent.library.mcp no file
agent.library.mcp %q: say its agent.library.mcpFormat, one of %s
```

### 4.2 写入与恢复语义

- 每个键原地修改，用户的注释和其他键保留；第一次写之前按原类型存原值（数字仍是数字）。
- 恢复时每个键还原，原来没有的键被删掉；文件从不整体覆盖。
- 已接入判定：存 Magpie key 的那个键仍等于该 key。
- 技能以链接或副本放进目录；取消时只拿走 Magpie 写的部分，原内容留在 Magpie 的备份里。

## 5. `own({ config, base, model })`

返回这一行选择器里 Agent 自己的模型：`[{ value, model, direct }]`。

- `value`：写入的模型值
- `model`：它在厂商那里的名字
- `direct`：它直连的厂商（`Google`、`OpenAI`、`Anthropic`）

不导出时，选择器只列出 Agent 当前的模型。

## 6. 运行时约束

- 在 Magpie 自己的进程里用 moejs 运行，只能导入插件内的文件，没有 Node API；`console.log` 进 Magpie 日志。
- 模块加载和 `connect` 各有一秒。
- 加载失败或 `connect` 抛错的插件，会在插件页那一行写明原因，并且什么都不写入。
- 没有定时器；需要定时器、监视文件或同步进应用配置时，包可以再带一个 Bun 模块作为 `main`，仍是 Agent 插件。

## 7. 上架元数据

| 字段 | 限制 |
| --- | --- |
| `magpie.name` | ≤ 80 字节 |
| `magpie.summary.zh` / `.en` | 各 ≤ 300 字节 |
| `magpie.icon` | `https://` 或 < 1 MB 的 `data:image/...` |
| `keywords` | 含 `magpie`、`magpie-plugin` |
| 社区包命名 | `@magpie-community/agent-<name>` |
