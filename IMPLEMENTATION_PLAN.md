IMPLEMENTATION_PLAN.md

Phase 1：目标测绘与 Magpie 契约锁死

目标
明确目标 Agent 的本地配置、Skill 与 MCP 实机规范，补齐 Magpie agent.library 与 mcpFormat 的真实 schema，并在写业务代码前拍板采用方案 A 还是方案 B。

任务清单

1. 采集目标 Agent 的实机信息：可执行文件名（bin）、模型配置文件路径与格式、模型键路径、网关地址/密钥字段名、User-Agent 特征（ua）、重启生效要求（notice）。
2. 采集目标 Agent 的资源库落盘规范：Skill 存放目录（全局路径与项目路径、目录内文件约定如 SKILL.md）、MCP 配置文件路径与 JSON/YAML/TOML 结构（是否支持 Streamable HTTP 与 stdio）、可选系统指令文件路径。
3. 核验 Magpie agent.library 完整契约：查看 usemagpie.ai/docs/zh/plugins 完整字段表或参考 @magpie-community/agent-* 现有插件，记录 library 所有精确键名及 mcpFormat 完整允许值列表。
4. 在隔离沙箱中用最小空壳探测一次非法 mcpFormat 的报错信息，确认 Magpie 对 library 字段的校验行为。
5. 对照目标 Agent 的 MCP 结构与 mcpFormat 白名单，做出架构决议（锁定方案 A，或记录触发方案 B 的硬证据）。

交付物

⚬ docs/TARGET_SPEC.md（目标 Agent 配置、Skill、MCP 实机样本与键路径映射表）
⚬ docs/LIBRARY_CONTRACT.md（核验后的 Magpie agent.library 字段清单与 mcpFormat 枚举表）
⚬ 架构决议记录（方案 A / 方案 B 选型结论）

验收标准

⚬ 目标 Agent 的模型、Skill、MCP 三处落盘路径与原始样本均有实机文件对照，无猜测项。
⚬ agent.library 的每个键名及 mcpFormat 枚举值均经过 Magpie 沙箱加载验证（合法值加载通过、非法值触发明确拒载报错）。
⚬ 明确结论：后续 Phase 2–3 是否需要引入 Bun main 模块。

Phase 2：最小插件骨架与模型网关接入

目标
搭建零构建仓库骨架，在 moejs 沙箱约束下实现 agent、connect()、own()，打通模型选择、网关转发与停用无损恢复。

任务清单

1. 初始化仓库目录结构与 package.json（仅声明 magpie.agent，不设 main/exports）。
2. 在 lib/transform.js 实现纯函数：buildConnectPatch(input)（处理 gateway.v1/gateway.key、按 native_endpoints 映射协议、按需处理 models 与 pricing 缺省规则）与 extractOwnModels(input)。
3. 编写薄入口 agent.js，仅导出 agent、connect、own（暂不写 library，保证单一变量验证）。
4. 编写 test/transform.test.js，用 bun test 覆盖常规模型、缺省 pricing、多模型列表更新、空配置文件等场景。
5. 编写 scripts/sandbox.sh，基于临时 HOME / XDG_CONFIG_HOME 与独立端口 127.0.0.1:3499 启动沙箱，测试插件加载与模型切换。

交付物

⚬ package.json、agent.js、lib/transform.js
⚬ test/transform.test.js
⚬ scripts/sandbox.sh

验收标准

⚬ bun test 全部通过。
⚬ 沙箱中执行 m plugin add ./magpie-agent-{name} 与 m plugin --json，插件状态正常且无加载错误，且未拉起 Bun 宿主进程。
⚬ 在测试配置文件中预置用户的其他合法字段（如 data_dir、context_window；注意 zimx 的 JSON 不支持注释或未知键）后，接入 Magpie 模型：目标配置原位更新、gateway.key 正确写入、Agent 请求经由 Magpie 网关返回正常响应且计入该 Agent 用量。
⚬ 关闭开关或切回 own() 原生模型后，配置文件完全恢复至修改前内容与原始数据类型，其余合法字段零丢失。

Phase 3：Skill 与 MCP 资源库映射实现

目标
基于 Phase 1 锁死的契约，打通 Skill 目录映射与 MCP 服务器配置合并，使目标 Agent 能消费 Magpie 资料库技能与 MCP 工具（含插件提供的 MCP 路由工具）。

任务清单

1. Skill 映射接入：在 agent.library 配置核验后的 Skill 目录字段，验证全局与项目级技能分配（软链或副本落盘）。
2. MCP 映射接入：
  ⚬ 若为方案 A：在 agent.library 配置核验后的 mcp 路径与 mcpFormat，打通标准服务器及 Magpie MCP 路由（含 /mcp/magpie/tools 或路由后的 短名__工具名）同步。
  ⚬ 若为方案 B：新增隔离的 Bun 同步模块处理非标 MCP 格式转换，内置写入前快照备份、幂等 diff 合并与卸载还原。
3. 可选指令映射：若目标 Agent 存在全局/项目规则文件，接入 Magpie 标记区注入。
4. 构造含「用户已有 Skill 目录 + 用户已有自定义 MCP 服务器 + 额外字段」的夹具环境，执行资源库分配与取消分配联调。

交付物

⚬ 更新后的 agent.js（含完整 library 配置；若为方案 B 则附独立同步模块与单测）
⚬ 资源库映射夹具（test/fixtures/：原始配置文件、预置 Skill、预置 MCP 配置）

验收标准

⚬ 在 Magpie 资源库中为该 Agent 分配 Skill 后，目标 Agent 技能目录中出现对应技能链接/副本，且目标 Agent 可正确识别并加载该技能。
⚬ 在 Magpie 资料库中启用 MCP 服务器（及至少一个工具插件）后，目标 MCP 配置文件中原位合并对应条目，用户原有 MCP 服务器与自定义字段完整保留，目标 Agent 可列出并调用映射的工具。
⚬ 取消分配或关闭接入后，仅移除 Magpie 注入的 Skill 链接/副本与 MCP 条目，用户原有 Skill 与 MCP 配置保持原样。

Phase 4：边界场景加固与端到端回归

目标
针对配置漂移、重复重载、性能超时与异常输入做破坏性验证，确保插件在真实日常使用中不会损坏用户环境。

任务清单

1. 幂等与高频变更测试：连续触发 Magpie 模型列表更新（多次调用 connect()）、反复开关插件与切换模型，检查目标配置与 MCP 文件是否产生重复键或残余片段。
2. 配置漂移测试：在已接入状态下手动修改受管键、删除部分字段或手动新增 MCP 条目，验证 Magpie 漂移提示及后续恢复行为是否安全。
3. 性能与错误边界测试：构造大规模模型列表（如 200+ 模型）测试 connect() 耗时，确保远低于 1 秒上限；模拟目标配置文件不存在、为空文件、格式损坏时的容错表现。
4. 沙箱全流程回归：将 Phase 2–4 的关键断言固化进 scripts/sandbox.sh，实现一键复现。

交付物

⚬ 加固后的 agent.js、lib/transform.js
⚬ 扩展后的单元测试集与一键回归脚本 scripts/sandbox.sh

验收标准

⚬ 大模型列表场景下 connect() 实测耗时稳定小于 50ms（远低于 1 秒红线）。
⚬ 连续 5 次「接入 → 修改模型 → 分配/取消 Skill 与 MCP → 断开」循环后，用户原始配置文件的哈希值与初始状态完全一致（或仅保留用户手动新增项）。
⚬ 配置文件不存在时能安全创建并写入；格式异常时优雅报错且不破坏原文件。

Phase 5：打包规范、文档完善与上架发布

目标
补齐插件发现页所需的元数据、文档与合规文件，将插件发布至个人 GitHub 仓库（及可选 npm）并验证在 Magpie 插件页可被正常发现和安装。

任务清单

1. 完善 package.json：magpie.name（不超过 80 字节）、magpie.summary（中英文各不超过 300 字节）、magpie.icon（https:// 或小于 1 MB 的 data:image/...）、keywords（包含 magpie、magpie-plugin）与 repository。
2. 编写清晰的 README.md：说明支持的目标 Agent 版本、会修改哪些文件路径、Skill/MCP 映射规则、沙箱测试命令以及卸载恢复机制。
3. 添加标准 LICENSE 文件，确保 GitHub 能正确识别许可证（避免 NOASSERTION）；检查所有被 agent.js 加载的源码文件均已提交进仓库。
4. 推送至个人公开 GitHub 仓库（非 fork、非归档），添加 magpie-plugin topic；如需从 npm 安装，执行 npm publish 并确认 repository 字段指向该仓库。
5. 使用全新沙箱通过 github:owner/repo（或 npm 包名）实际安装并走完一次干净冒烟。

交付物

⚬ 完整发布版仓库（含 package.json、README.md、LICENSE 及全部源码）
⚬ GitHub 仓库已打 magpie-plugin topic（可选已发布 npm 包）

验收标准

⚬ 全新沙箱执行 m plugin add github:owner/repo 可零报错安装并正常接入模型、Skill 与 MCP。
⚬ 等待 GitHub 同步窗口（约 10 分钟）后，插件出现在 Magpie 的「插件 → 发现 → 非官方插件 · GitHub」列表中，名称、简介、图标与许可证显示正确。
⚬ 详情页正常渲染 README.md，分享链接 [https://usemagpie.ai/p/github/owner/repo](https://usemagpie.ai/p/github/owner/repo) 可唤起对应安装确认弹窗。
