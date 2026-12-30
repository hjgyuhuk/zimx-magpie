DESIGN.md

1. 目标与系统硬边界

我们要构建一个 Magpie Agent 插件，将未内置的目标 Agent 接入 Magpie，实现三条核心能力：

⚬ 模型网关接管：在 Magpie Agent 页选择模型后，原位写入网关地址、专属 gateway.key 与模型名；停用或切回原生模型时无损恢复。
⚬ Skill 映射：将 Magpie 资源库分配给该 Agent 的技能，以符号链接或副本形态映射到目标 Agent 的技能目录。
⚬ MCP 映射：将 Magpie 资料库及 MCP 路由中的服务器配置原位合并到目标 Agent 的 MCP 配置文件中，保留用户原有服务器与自定义字段。

Magpie 运行时硬边界（不可违反）：

⚬ 执行引擎：agent.js 运行在 Magpie 主进程内嵌的 moejs（Go JS 引擎）中，不是 Bun。
⚬ 能力裁剪：仅支持标准 JS 与插件目录内相对路径导入；无 node_modules、无文件系统 API、无 fetch、无定时器。
⚬ 超时红线：模块加载上限 1 秒，connect() 执行上限 1 秒；任一环节抛错或超时，Magpie 不写入任何配置并在插件页报错。
⚬ 进程最小化：只要 package.json 不声明 main 与 exports，Magpie 就不会为该插件启动 Bun 宿主进程。

2. 架构选型与路径收敛

在锁定目标 Agent 的真实 MCP/Skill 格式之前，我们先保留两种架构假设，并用 Phase 1 的核验结果作为唯一切换开关：

维度	方案 A：纯声明式 moejs 插件（默认首选）	方案 B：moejs + Bun Sidecar 混合模式（兜底）
核心机制	全部通过 agent.library 声明，由 Magpie 内核负责 Skill 链接/复制、MCP 合并、备份与回滚	agent.js 负责模型与受支持的声明；另挂 main（Bun 模块）处理非标 MCP 转换或文件同步
进程与状态	零常驻进程、零自管状态、不拉起 Bun 宿主	启动 Bun 宿主，需自管文件锁、幂等合并、备份与清理
适用条件	目标 Agent 的 MCP 格式命中 Magpie mcpFormat 枚举，且 Skill 为标准目录形态	目标 Agent 使用非标 MCP 结构（不在 mcpFormat 列表内）或非文件存储（如 SQLite）
决策原则	默认采用	必须付房租：仅当方案 A 被实测证伪时启用

收敛约束：无论目标 Agent 多复杂，先用方案 A 跑通；绝不提前引入 Bun 依赖或构建流水线。

3. 目录结构与职责切分

遵循零构建、源码直出原则（同时满足 GitHub magpie-plugin 直接安装的约束，避免 dist 缺失导致无法收录）：

magpie-agent-{name}/
├── package.json            # 声明 magpie.agent 与上架元数据（无 main/exports）
├── agent.js                # moejs 入口：只导出 agent、connect、own
├── lib/
│   └── transform.js        # 纯函数：协议选择、模型键映射、own() 解析（无宿主依赖）
├── test/
│   └── transform.test.js   # bun test 单元测试
├── scripts/
│   └── sandbox.sh          # 独立 HOME/XDG 沙箱冒烟脚本
├── LICENSE                 # 标准 SPDX 许可证（避免 GitHub NOASSERTION）
└── README.md               # 插件详情页展示文档


切分理由：agent.js 保持极薄且只做协议适配；纯逻辑沉入 lib/transform.js，既能被 moejs 相对导入，又能直接在本地用 bun test 跑全量单测，规避入口文件意外导出辅助函数的问题。

4. 核心契约设计

4.1 package.json 声明

{
  "name": "magpie-agent-{name}",
  "version": "0.1.0",
  "description": "Magpie agent plugin for {Name}: gateway, skills, and MCP mapping",
  "type": "module",
  "license": "MIT",
  "keywords": ["magpie", "magpie-plugin", "{name}"],
  "magpie": {
    "name": "{Name}",
    "summary": {
      "zh": "为 {Name} 接入 Magpie 模型网关、Skill 与 MCP 资源库映射。",
      "en": "Connect {Name} to Magpie gateway, skills, and MCP library."
    },
    "agent": "./agent.js"
  }
}


4.2 agent 元数据与 library 映射契约

// agent.js（骨架示意，library 内字段名须经 Phase 1 核验锁死）
import { buildConnectPatch, extractOwnModels } from "./lib/transform.js"

export const agent = {
  id: "{agent-id}",
  name: "{Agent Name}",
  bin: "{cli-binary}",
  config: "~/.{agent}/config.{json|yaml|toml}",
  model: "{model.key.path}",
  prefix: "{optional-prefix/}",
  ua: ["{user-agent-token}"],
  notice: "{Restart or reload notice for user}",

  // 资源库映射：由 Magpie 内核统一执行原位合并、备份与卸载回滚
  // [CONTRACT-TODO]: Phase 1 按官方文档完整表或社区 agent-* 源码核验精确键名与枚举值
  library: {
    // 1) Skill 映射：目标 Agent 的全局/项目技能目录，Magpie 负责软链或复制
    skills: "{verified_skills_dir_or_config}",
    // 2) MCP 映射：目标配置文件路径与格式；mcp 与 mcpFormat 必须成对且命中白名单
    mcp: "{verified_mcp_config_path}",
    mcpFormat: "{verified_mcp_format_enum}",
    // 3) 指令映射（可选）：在两行 Magpie 标记间注入，取消时剥离
    // instructions: "{verified_instructions_path}",
  },
}

export function connect(input) {
  return buildConnectPatch(input)
}

export function own(input) {
  return extractOwnModels(input)
}


4.3 connect() 与状态锚点设计

1. 输入消费：
  ⚬ gateway：使用 gateway.v1（带 /v1）或 gateway.url（视目标 Agent 是否自行拼接 /v1），写入 gateway.key 作为该 Agent 的独立鉴权与用量追踪键。
  ⚬ model / models：根据 native_endpoints 判断直连协议（/v1/chat/completions、/v1/responses、/v1/messages），必要时写入模型列表及 context / output / pricing（注意文档约定：未知价格字段直接省略，绝不写空或 0）。
  ⚬ decisionModels：若目标 Agent 支持轻量路由/标题模型，按需映射，否则忽略。
2. 接入判定与漂移保护：
  ⚬ Magpie 通过检测存放 gateway.key 的配置键是否仍等于该值来判定「已接入」。
  ⚬ connect() 返回的键路径必须稳定且最小化：只写让网关生效所必需的键，不触碰无关配置，确保用户注释与其他字段原样保留。
3. own() 原生模型回显：
  ⚬ 解析目标配置文件，返回 [{ value, model, direct }]，使用户在 Magpie 选择器中可一键切回该 Agent 的直连原生模型并触发自动恢复。

4.4 Skill 与 MCP 映射语义

⚬ Skill 映射：
  ⚬ 写入边界：仅托管由 Magpie 分配的技能（支持按项目或全局分配），禁止覆盖用户手动放入技能目录的同名目录。
  ⚬ 卸载边界：关闭接入或取消分配时，仅移除 Magpie 创建的链接/副本。
⚬ MCP 映射：
  ⚬ 合并语义：与用户原有 MCP 服务器共存于同一文件，保留用户自定义字段（如 env、超时、自定义参数）。
  ⚬ 路由兼容：支持 Magpie 开启 MCP 路由后注入的统一入口（含插件工具自动生成的 短名__工具名 命名空间），以及静态注册 /mcp/magpie/tools 的 Streamable HTTP 形态。
  ⚬ 强校验门控：mcpFormat 缺失或不在 Magpie 允许列表中会导致整个插件拒载，必须在单测与沙箱测试中做正向与负向双校验。

5. 失败模式与防线

风险点	触发表现	设计防线
mcpFormat 枚举不匹配	插件直接拒绝加载	Phase 1 锁死真实枚举；CI/本地脚本自动执行 m plugin --json 检查加载错误字段
connect() 超过 1 秒或抛异常	不写入任何配置，UI 显示失败	lib/transform.js 保持纯同步 O(N) 计算，禁用正则回溯与深拷贝膨胀
模型列表变更触发重复 connect()	配置文件重复写入或污染用户键	保证 connect() 输出完全幂等，键集合固定
测试污染宿主机真实 Magpie 配置	破坏个人账号与已有 Agent 配置	强制全部本地验证走 mktemp -d 隔离的 HOME / XDG_CONFIG_HOME 沙箱
方案 A 无法覆盖非标 MCP 格式	强行写错 mcpFormat 导致整包不可用	立即切入方案 B 评审，分离 skills（声明式）与 mcp（Bun 同步器），并强制实现原子备份/回滚
