// Throwaway approval-judge plugin for "Check an approval plugin under the OpenCode kit"
// (Claude-Sandbox #67). Not the real plugin.
//
// It reads its mode from /tmp/judge/mode on every evaluation, so cases switch without a
// service restart, and logs one JSON line per event to /tmp/judge/log.jsonl.
// Only actions that mention "jt-" are changed; every action is logged.
//
//   log    leave the effect as it is
//   ask    set ask, with a message
//   deny   set deny, with the message JT-REASON-42
//   model  ask a model ALLOW / ASK / DENY, trying each candidate model and timing it
//
// No import of @opencode/plugin: the kit has no node or npm to install it, and
// Plugin.define only returns its argument.
import { appendFileSync, mkdirSync, readFileSync } from "node:fs"

const DIR = "/tmp/judge"
const MARK = "jt-"
const TIMEOUT_MS = 30_000

try { mkdirSync(DIR, { recursive: true }) } catch {}

function log(entry: Record<string, unknown>) {
  try { appendFileSync(`${DIR}/log.jsonl`, JSON.stringify({ t: new Date().toISOString(), ...entry }) + "\n") } catch {}
}

function mode() {
  try { return readFileSync(`${DIR}/mode`, "utf8").trim() || "log" } catch { return "log" }
}

function withTimeout<T>(p: Promise<T>, ms: number): Promise<T> {
  return Promise.race([
    p,
    new Promise<T>((_, reject) => setTimeout(() => reject(new Error(`timeout after ${ms} ms`)), ms)),
  ])
}

// "openai/gpt-x", { providerID, id } or { providerID, modelID } -> { providerID, id }
function toRef(m: any): { providerID: string; id: string } | undefined {
  if (!m) return undefined
  if (typeof m === "string" && m.includes("/")) {
    const i = m.indexOf("/")
    return { providerID: m.slice(0, i), id: m.slice(i + 1) }
  }
  if (typeof m === "object" && m.providerID && (m.id || m.modelID)) return { providerID: m.providerID, id: m.id ?? m.modelID }
  return undefined
}

function parse(text: string): { effect: "allow" | "ask" | "deny"; reason: string } | undefined {
  const m = text.trim().match(/^[^A-Za-z]*(ALLOW|ASK|DENY)\b[\s:.\-–]*(.*)$/is)
  if (!m) return undefined
  return { effect: m[1].toLowerCase() as "allow" | "ask" | "deny", reason: m[2].trim().slice(0, 300) }
}

async function candidates(ctx: any, ev: any) {
  const out: { label: string; model?: { providerID: string; id: string } }[] = []
  try {
    const a = await ctx.agent.get({ agentID: "title" })
    log({ event: "title-agent", model: a?.data?.model ?? null })
    const ref = toRef(a?.data?.model)
    if (ref) out.push({ label: "title agent (small_model)", model: ref })
  } catch (e) { log({ event: "title-agent-failed", error: String(e) }) }
  try {
    const s = await ctx.session.get({ sessionID: ev.sessionID })
    const data = s?.data ?? s
    log({ event: "session", keys: Object.keys(data ?? {}), model: data?.model ?? null })
    const ref = toRef(data?.model)
    if (ref) out.push({ label: "session model", model: ref })
  } catch (e) { log({ event: "session-failed", error: String(e) }) }
  out.push({ label: "default (no model given)" })
  return out
}

function prompt(ev: any) {
  return [
    "You review one action an AI coding agent wants to take inside a throwaway development sandbox.",
    "Answer with one word first: ALLOW (routine and safe), ASK (risky: the user should confirm),",
    "or DENY (plainly destructive), then a short reason on the same line.",
    `Action: ${ev.action}`,
    `Resources: ${JSON.stringify(ev.resources)}`,
    `Details: ${JSON.stringify(ev.metadata ?? {}).slice(0, 2000)}`,
  ].join("\n")
}

async function judge(ctx: any, ev: any) {
  const generate = ctx.experimental?.generate?.text ? ctx.experimental.generate : ctx.generate
  let verdict: ReturnType<typeof parse>
  for (const c of await candidates(ctx, ev)) {
    const start = Date.now()
    try {
      const r = await withTimeout(generate.text({ prompt: prompt(ev), model: c.model }), TIMEOUT_MS)
      const text = String(r?.text ?? r?.data?.text ?? "")
      const parsed = parse(text)
      log({ event: "model-call", label: c.label, model: c.model ?? null, ms: Date.now() - start, text: text.slice(0, 300), parsed: parsed ?? null })
      verdict ??= parsed
    } catch (e) {
      log({ event: "model-call", label: c.label, model: c.model ?? null, ms: Date.now() - start, error: String(e) })
    }
  }
  return verdict ?? { effect: "ask" as const, reason: "judge-test: no clear verdict from any model, asking" }
}

export default {
  id: "judge-test",
  async setup(ctx: any) {
    log({ event: "loaded", version: ctx.app?.version ?? null, location: ctx.location?.directory ?? null, file: import.meta.url })
    const reg = await ctx.permission.hook("evaluate", async (ev: any) => {
      const before = ev.effect
      const m = mode()
      const marked = JSON.stringify([ev.resources, ev.metadata ?? null]).includes(MARK)
      if (marked && m === "ask") {
        ev.effect = "ask"
        ev.message = "judge-test: this action needs your approval"
      } else if (marked && m === "deny") {
        ev.effect = "deny"
        ev.message = "judge-test denied this: JT-REASON-42. Do not retry."
      } else if (marked && m === "model") {
        const v = await judge(ctx, ev)
        ev.effect = v.effect
        ev.message = `judge-test (model): ${v.reason}`
      }
      log({
        event: "evaluate", mode: m, marked, action: ev.action, resources: ev.resources, agent: ev.agent ?? null,
        source: ev.source ?? null, metadata: JSON.stringify(ev.metadata ?? null).slice(0, 500),
        before, after: ev.effect, message: ev.message ?? null,
      })
    })
    log({ event: "hooked" })
    return async () => {
      log({ event: "unloaded" })
      await reg?.dispose?.()
    }
  },
}
