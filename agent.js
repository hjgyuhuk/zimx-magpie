import { buildConnectPatch, extractOwnModels } from "./lib/transform.js"

// zimx keeps its endpoint in one file: ~/.config/zimx/config.json
//   api_key   the key zimx sends
//   base_url  the endpoint, already ending in /v1
//   model     the model id zimx asks for
// Its AGENTS.md, skills/ and mcp.json sit in the same directory.
export const agent = {
  id: "zimx",
  name: "zimx",
  bin: "zimx",
  dir: "~/.config/zimx",
  config: "~/.config/zimx/config.json",
  model: "model",
  ua: ["zig/"],
  notice: "zimx reads config.json when it starts: restart zimx to use the new model.",
  library: {
    instructions: "~/.config/zimx/AGENTS.md",
    // mcp/mcpFormat stay undeclared: Magpie's "claude" writer adds "type"
    // ("stdio" and "http") to every entry, and zimx 0.1.0 rejects unknown fields,
    // failing the whole mcp.json. Re-add both once zimx accepts "type".
    skills: "~/.config/zimx/skills",
  },
}

export function connect(input) {
  return buildConnectPatch(input)
}

export function own(input) {
  return extractOwnModels(input)
}
