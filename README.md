# magpie-agent-zimx

把 zimx 接进 Magpie：选模型即走网关，资源库里的技能与 AGENTS.md 同步到 zimx 的配置目录。

> 当前版本暂不映射 MCP 服务器（原因见[已知边界](#已知边界)），以保护 zimx 的 `mcp.json` 不被 `type` 字段整份拒载。

## 安装

从 GitHub 安装：

```sh
magpie plugin add github:hjgyuhuk/magpie-agent-zimx
```

或本地路径安装：

```sh
magpie plugin add ./magpie-agent-zimx
```

插件声明在 `package.json` 的 `"magpie": { "agent": "./agent.js" }`，`agent.js` 与同目录的 `lib/` 一起加载，无需构建步骤。

## 会改哪些文件

| 文件 | Magpie 写什么 | 说明 |
| --- | --- | --- |
| `~/.config/zimx/config.json` | `api_key`、`base_url`、`model` | 只动这三个键，其余合法键及其原始类型原样保留 |
| `~/.config/zimx/AGENTS.md` | Magpie 两行标记之间的指令块 | 取消时只剥离标记区 |
| `~/.config/zimx/skills/` | 分配的技能（软链接） | 目录不存在时由 Magpie 自动创建；只移除 Magpie 创建的链接 |

`mcp.json` 当前不由本插件声明或修改，用户已有的 MCP 配置保持原样。

注意：zimx 的 `config.json` 使用严格 JSON 解析，**本身不支持注释，也不接受白名单外的未知键**（否则报 `InvalidConfigJson` 拒绝启动）。

## 恢复

关掉 Agent 行的开关，或选回 zimx 自己的模型：三个键按原类型还原，原来没有的键被删除。`AGENTS.md` 与 `skills/` 只移除 Magpie 写入的部分，文件从不整体覆盖。以上恢复行为已在隔离沙箱中实测验证（`disconnect` 后 `config.json` 与初始文件逐字节一致）。

zimx 在启动时读 `config.json`，换模型后需要重启 zimx。

## 开发

```sh
bun test
sh scripts/sandbox.sh
```

- `lib/transform.js` 是纯函数，不碰文件系统，`agent.js` 只做导出。
- `scripts/sandbox.sh` 在临时 `HOME` / `XDG_CONFIG_HOME` 下配合 `MAGPIE_TEST_SANDBOX=1` 和独立 `MAGPIE_ADDR`（默认 `127.0.0.1:3499`，可用 `SANDBOX_PORT` 覆盖）运行，不会读写真实 Magpie 配置，也不依赖正在运行的 Magpie GUI。可用 `MAGPIE=/path/to/magpie` 指定二进制。
- 沙箱脚本带完整断言：插件加载错误捕获（`didn't load`）、`zimx` 注册识别、网关三键写入、已接入时不把网关模型列为原生模型、技能链接与目录自动创建、指令块写入与剥离、切回原生模型恢复端点与密钥、断开恢复逐字节一致、用户 `mcp.json` 全程不变。

## 已知边界

- **MCP 暂不映射（待 zimx 支持 `type` 字段）**：实测 Magpie 的 `claude` writer 对 **stdio 和 HTTP 服务器都会写入 `"type"`**（stdio 为 `"type": "stdio"`，HTTP 为 `"type": "http"`），不只限于 MCP 路由。而 zimx 0.1.0 的 MCP 解析器做字段白名单校验，`type` 不在其中，遇到 `type` 会报 `server '…' has unknown field 'type'` 并拒绝**整份** `mcp.json`（含用户自己的服务器）。因此插件当前不声明 `library.mcp` 与 `mcpFormat`：
  - 用户原有 `mcp.json` 不受任何影响，`library sync` 也不会改动它；
  - 在 Magpie 里把 MCP 服务器直接点名分给 zimx 时，Magpie 会拒绝并提示 `agent.library.mcp names none`（分给其他支持 MCP 的 agent 不受影响）；
  - 待 zimx 解析器支持并忽略 `type` 后，在 `agent.js` 的 `library` 中加回下面两行即可恢复 MCP 映射：
    ```js
    mcp: "~/.config/zimx/mcp.json",
    mcpFormat: "claude",
    ```
- **仅支持默认配置目录 `~/.config/zimx`**：`agent.js` 中的路径固定为 `~/.config/zimx`。若设置了非默认的 `XDG_CONFIG_HOME`（zimx 改读 `$XDG_CONFIG_HOME/zimx`）或 `ZIMX_CONFIG_PATH`（zimx 改读该文件，且 `mcp.json` 跟随 `config.json` 所在目录读取），插件写入的位置不会跟随，zimx 实际读不到。
- **`own()` 的网关 key 识别规则**：Magpie 本机模式写入 `config.json` 的 `api_key` 实测为占位值 `"magpie-zimx"`（不是 `sk-...`），远端/鉴权模式为 `"sk-magpie-..."` 前缀。`extractOwnModels` 按这两种形态判断当前是否由 Magpie 接管；若未来 Magpie 修改 key 形态，`lib/transform.js` 需同步调整。
- **`context_window` 不随模型自动调整**：插件只写网关必需的键，不改动 `context_window`。切换上下文窗口差异较大的模型后，如需精确控制压缩阈值，请自行核对 `config.json` 中的 `context_window`。
