// Pure functions behind agent.js. No host APIs, no I/O: the same module runs
// under moejs and under bun test.

// Two gateway key shapes Magpie writes into api_key (verified in a sandbox):
//   "magpie-zimx"    local placeholder key
//   "sk-magpie-..."  key minted by Magpie (Magpie forbids user keys with it)
// Do not match bare "sk-m": it misses the local key and can hit user keys.
const MAGPIE_LOCAL_GATEWAY_KEY = "magpie-zimx"
const MAGPIE_KEY_PREFIX = "sk-magpie-"

// The two keys Magpie writes beside the model id. Nothing else is touched, so
// zimx's other settings and the user's comments survive every write.
export function buildConnectPatch(input) {
  const gateway = input?.gateway
  const v1 = gateway?.v1
  const key = gateway?.key
  if (typeof v1 !== "string" || v1 === "") {
    throw new Error("magpie-agent-zimx: connect() needs gateway.v1")
  }
  if (typeof key !== "string" || key === "") {
    throw new Error("magpie-agent-zimx: connect() needs gateway.key")
  }
  return { api_key: key, base_url: v1 }
}

// zimx has one model slot, so its own models are whatever config.json holds.
// While Magpie holds that slot the value is a gateway id, not zimx's own, and
// the selector must not offer it as a way back.
export function extractOwnModels(input) {
  const config = input?.config
  const model = config?.model
  if (typeof model !== "string" || model === "") return []
  if (isMagpieGatewayKey(config.api_key)) return []
  return [{ value: model, model }]
}

function isMagpieGatewayKey(value) {
  if (typeof value !== "string") return false
  return value === MAGPIE_LOCAL_GATEWAY_KEY || value.startsWith(MAGPIE_KEY_PREFIX)
}
