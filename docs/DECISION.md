# 架构决议：方案 A（纯声明式）

日期：2026-12-26
状态：已锁定，Phase 2–3 按此执行

## 结论

采用**方案 A**：全部通过 `agent.library` 声明，由 Magpie 内核负责 Skill 链接/复制、MCP 合并、备份与回滚。
不引入 Bun `main` 模块，不建构建流水线。

## 依据

1. **模型配置是标准 JSON。** `~/.config/zimx/config.json` 只有 `api_key`、`base_url`、`model` 三个键需要写，
   Magpie 的原位写入 + 按类型备份 + 卸载还原直接可用，无需中间层。
2. **技能是标准目录形态。** `~/.config/zimx/skills/<name>/SKILL.md`，命中 `library.skills` 的约定。
3. **指令是单个 Markdown。** `~/.config/zimx/AGENTS.md`，命中 `library.instructions` 的两行标记注入。
4. **MCP 命中白名单格式。** `mcp.json` 是 `{"mcpServers": {…}}`，即 `mcpFormat: "claude"`，
   在 20 个允许值之内（见 `LIBRARY_CONTRACT.md` 第 4.1 节）。

## 唯一偏差：`type` 字段（2026-12-30 沙箱联调后修正）

> **2026-12-30 后续更新：已解决。** zimx 已支持并校验 `type`（接受 `stdio`、`http` 等枚举，并校验与 `command`/`url` 的对应关系），与 Magpie `claude` writer 的输出兼容。插件已恢复 `library.mcp` 与 `mcpFormat: "claude"`，沙箱验证通过，详见下方「当前状态」。

**修正此前判断**：偏差不止出现在 HTTP 服务器或 MCP 路由上。2026-12-30 在隔离沙箱中实测，
Magpie 的 `claude` writer 对 **stdio 服务器同样写入 `"type":"stdio"`**（并附带 `env:{"DO_NOT_TRACK":"1"}`），
实际落盘样本：

```json
{
  "mcpServers": {
    "stdio-srv2": {
      "type": "stdio",
      "command": "echo",
      "args": ["hello"],
      "env": { "DO_NOT_TRACK": "1" }
    },
    "http-srv": {
      "type": "http",
      "url": "http://127.0.0.1:39873/mcp"
    }
  }
}
```

zimx 0.1.0（含 2026-12-28 编译的二进制）对 `type: "stdio"` 与 `type: "http"` 做白名单校验，`type` 不在其中，实测报：

```
zimx: invalid mcp config: …/mcp.json: server 'stdio-srv2' has unknown field 'type'
```

后果：只要给 zimx 分配**任意一个**资源库 MCP 服务器（无需开启 MCP 路由），整份 `mcp.json`
（含用户自己的服务器）就会加载失败。

## 为什么不用方案 B 绕过

方案 B 的 Bun sidecar 要自己实现写入前快照、幂等 diff 合并、卸载还原和文件锁，代价远高于收益：

- 根因是 zimx 的解析器多一个白名单字段，不是 Magpie 写错了格式；
- 方案 B 写的仍是同一个 `mcp.json`，只是绕过 Magpie 的 writer，幂等与回滚要重写一遍；
- zimx 是自有项目，让解析器接受并忽略 `type` 是一处改动。

因此偏差在 **zimx 侧修**，不在插件侧加进程。

## 触发方案 B 的硬条件

同时满足才重新评审：

1. zimx 上游不接受 `type` 的改动（解析器白名单收紧是设计意图）；
2. 必须让 zimx 使用 Magpie 映射的 MCP，且不能接受手工维护 `mcp.json`（手工维护去掉 `type` 后已可正常使用，见 `TARGET_SPEC.md` 3.1）。

## 当前状态（2026-12-30 更新）

- 网关接管、Skill 映射、指令映射：均已在真实 Magpie 沙箱联调通过，可直接用。
  - 网关本机模式下 `connect()` 收到的 `gateway.key` 实测为占位值 `"magpie-zimx"`（非 `sk-` 前缀），
    `extractOwnModels` 已按 `"magpie-zimx"` 与 `"sk-magpie-"` 前缀识别接入态。
  - `skills/` 目录不存在时 Magpie 会自动创建并建立软链接，无需用户预建。
- MCP 映射：**已恢复**，继续保持纯方案 A，不引入 Bun sidecar。`agent.js` 已加回 `mcp: "~/.config/zimx/mcp.json"` 与 `mcpFormat: "claude"`。
  - 修复后的 zimx 接受并校验 `type`：允许 `stdio`、`http`、`streamable-http`、`streamable_http`，并校验 `stdio` 配 `command`、`http` 配 `url`。Magpie `claude` writer 写入的 `type` 与字段组合全部落在 zimx 白名单内（含 stdio 附带的 `env.DO_NOT_TRACK`）。
  - 沙箱已验证：stdio 与 HTTP 服务器合并进用户 `mcp.json`、用户原有服务器与自定义字段保留、zimx 二进制实机加载同步后的 `mcp.json` 无配置解析错误、取消分配只移除受管条目且 `mcp.json` 恢复为与初始文件逐字节一致。
  - 兼容提醒：未包含 `type` 修复的旧 zimx 二进制仍会因 `unknown field 'type'` 拒载整份 `mcp.json`。

## 复现命令

```sh
# 契约来源
curl -sSL https://usemagpie.ai/docs/zh/plugins

# zimx 字段与解析器约束
strings -a ~/.local/bin/zimx | grep -o -E '.{0,120}has unknown field.{0,120}'
printf '{"mcpServers":{"p":{"type":"http","url":"http://127.0.0.1:3425/mcp/magpie/tools"}}}' > "$T/mcp.json"
ZIMX_CONFIG_PATH="$T/config.json" ZIMX_DATA_DIR="$T/data" zimx run hi

# Magpie 的写入模板（HTTP；stdio 的 type 字段见上方沙箱实测 JSON）
strings -a /Applications/magpie.app/Contents/MacOS/magpie | grep -F -o '"type":"http","url":' | head -1
```
