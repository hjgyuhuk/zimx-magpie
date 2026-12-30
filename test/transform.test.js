import { describe, expect, it } from "bun:test"

import { buildConnectPatch, extractOwnModels } from "../lib/transform.js"

const gateway = {
  url: "http://127.0.0.1:3425",
  v1: "http://127.0.0.1:3425/v1",
  key: "sk-magpie-test-key",
}

// Captured from a real Magpie connect() call in an isolated sandbox.
const sandboxConnectInput = {
  agent: { config: "/tmp/zimx/config.json", id: "zimx" },
  decisionModels: [],
  gateway: { key: "magpie-zimx", url: "http://127.0.0.1:3499", v1: "http://127.0.0.1:3499/v1" },
  model: {
    context: 0,
    efforts: [],
    id: "testprov/m1",
    images: false,
    name: "m1 · testprov",
    native_endpoints: ["/v1/chat/completions"],
    output: 0,
  },
  models: [
    {
      context: 0,
      efforts: [],
      id: "testprov/m1",
      images: false,
      name: "m1 · testprov",
      native_endpoints: ["/v1/chat/completions"],
      output: 0,
    },
  ],
}

describe("buildConnectPatch", () => {
  it("writes the gateway endpoint and key", () => {
    expect(buildConnectPatch({ gateway })).toEqual({
      api_key: "sk-magpie-test-key",
      base_url: "http://127.0.0.1:3425/v1",
    })
  })

  it("maps Magpie's local placeholder key from a real connect payload", () => {
    expect(buildConnectPatch(sandboxConnectInput)).toEqual({
      api_key: "magpie-zimx",
      base_url: "http://127.0.0.1:3499/v1",
    })
  })

  it("writes the same keys on every call without mutating input", () => {
    const snapshot = structuredClone(sandboxConnectInput)
    const first = buildConnectPatch(sandboxConnectInput)
    expect(buildConnectPatch(sandboxConnectInput)).toEqual(first)
    expect(Object.keys(first).sort()).toEqual(["api_key", "base_url"])
    expect(sandboxConnectInput).toEqual(snapshot)
  })

  it("refuses a gateway without v1", () => {
    expect(() => buildConnectPatch({ gateway: { key: "sk-magpie-test-key" } })).toThrow(/gateway\.v1/)
    expect(() => buildConnectPatch({ gateway: { v1: "", key: "sk-magpie-test-key" } })).toThrow(/gateway\.v1/)
  })

  it("refuses a gateway without key", () => {
    expect(() => buildConnectPatch({ gateway: { v1: gateway.v1 } })).toThrow(/gateway\.key/)
    expect(() => buildConnectPatch({ gateway: { v1: gateway.v1, key: "" } })).toThrow(/gateway\.key/)
  })

  it("refuses a missing gateway", () => {
    expect(() => buildConnectPatch({})).toThrow(/gateway\.v1/)
    expect(() => buildConnectPatch()).toThrow(/gateway\.v1/)
  })
})

describe("extractOwnModels", () => {
  it("lists zimx's own model while the user holds the key", () => {
    const config = { api_key: "sk-user-key", model: "longcat/LongCat-2.6-Flash-Preview" }
    expect(extractOwnModels({ config })).toEqual([
      { value: "longcat/LongCat-2.6-Flash-Preview", model: "longcat/LongCat-2.6-Flash-Preview" },
    ])
  })

  it("lists an empty-key config's model as native", () => {
    const config = { api_key: "", model: "longcat/LongCat-2.6-Flash-Preview" }
    expect(extractOwnModels({ config })).toEqual([
      { value: "longcat/LongCat-2.6-Flash-Preview", model: "longcat/LongCat-2.6-Flash-Preview" },
    ])
  })

  it("does not mistake a user key starting with sk-m for a magpie key", () => {
    const config = { api_key: "sk-my-own-gateway-key", model: "vendor/model-x" }
    expect(extractOwnModels({ config })).toEqual([{ value: "vendor/model-x", model: "vendor/model-x" }])
  })

  it("lists nothing while magpie holds the slot with its local placeholder key", () => {
    const config = { api_key: "magpie-zimx", base_url: "http://127.0.0.1:3499/v1", model: "testprov/m1" }
    expect(extractOwnModels({ config, model: "testprov/m1" })).toEqual([])
  })

  it("lists nothing while magpie holds the slot with an sk-magpie- key", () => {
    const config = { api_key: "sk-magpie-abc123", base_url: gateway.v1, model: "testprov/m1" }
    expect(extractOwnModels({ config, model: "testprov/m1" })).toEqual([])
  })

  it("lists nothing without a model", () => {
    expect(extractOwnModels()).toEqual([])
    expect(extractOwnModels({})).toEqual([])
    expect(extractOwnModels({ config: {} })).toEqual([])
    expect(extractOwnModels({ config: { model: "" } })).toEqual([])
    expect(extractOwnModels({ config: { model: 42 } })).toEqual([])
  })
})
