// sandbox/guard-rm.ts, OpenCode's rm guard plugin, installed as prepare installs it:
// plugins/guard-rm.ts with guard-rm.py one folder up. Each test calls its execute.before hook
// as OpenCode would. guard-rm.py's own rules are tested in guard-rm.bats, not here.
import { afterAll, beforeAll, describe, expect, test } from "bun:test"
import { copyFileSync, mkdirSync, mkdtempSync, realpathSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const repo = join(import.meta.dir, "..")
let root: string
let project: string
let hook: (event: any) => Promise<void>

beforeAll(async () => {
  root = realpathSync(mkdtempSync(join(tmpdir(), "guard-rm-")))
  const config = join(root, "config")
  mkdirSync(join(config, "plugins"), { recursive: true })
  copyFileSync(join(repo, "sandbox", "guard-rm.ts"), join(config, "plugins", "guard-rm.ts"))
  copyFileSync(join(repo, "sandbox", "guard-rm.py"), join(config, "guard-rm.py"))
  project = join(root, "project")
  mkdirSync(join(project, "sub", ".git"), { recursive: true })
  mkdirSync(join(project, "sub", "build"), { recursive: true })
  const plugin = (await import(join(config, "plugins", "guard-rm.ts"))).default
  await plugin.setup({
    location: { directory: project },
    tool: { hook: async (name: string, fn: any) => { if (name === "execute.before") hook = fn } },
  })
})

afterAll(() => rmSync(root, { recursive: true, force: true }))

const shell = (command: string, workdir?: string) =>
  hook({ tool: "shell", input: { command, workdir }, sessionID: "ses_1", agent: "build" })

// Runs fn with no python3 on PATH.
async function withoutPython(fn: () => Promise<unknown>) {
  const path = process.env.PATH
  process.env.PATH = join(root, "empty-bin")
  try { return await fn() } finally { process.env.PATH = path }
}

describe("guard-rm plugin", () => {
  test("a recursive rm of a repo in the project throws with the script's message", async () => {
    await expect(shell(`rm -rf ${project}/sub`)).rejects.toThrow(
      `Blocked: this would delete ${project}/sub, a project folder or a repo in ${project}.`,
    )
  })

  test("the script's advice to run it by hand reaches the agent", async () => {
    await expect(shell("rm -rf sub")).rejects.toThrow(`they run it themselves with: ! rm -rf ${project}/sub`)
  })

  test("a relative path is read from the call's workdir", async () => {
    await expect(shell("rm -r ../../sub", join(project, "sub", "build"))).rejects.toThrow("Blocked:")
  })

  test("an allowed rm passes", async () => {
    await expect(shell("rm -rf sub/build")).resolves.toBeUndefined()
  })

  test("other tools are not checked", async () => {
    await expect(hook({ tool: "read", input: { filePath: `${project}/sub` } })).resolves.toBeUndefined()
  })

  test("no Python: a recursive rm is refused, and the user is told to run it", async () => {
    await withoutPython(() =>
      expect(shell("rm -rf sub/build")).rejects.toThrow("! rm -rf sub/build"),
    )
    await withoutPython(() => expect(shell("echo x && rm -R -v sub/build")).rejects.toThrow("python3"))
    await withoutPython(() => expect(shell("sudo rm --recursive sub/build")).rejects.toThrow("python3"))
  })

  test("no Python: other commands still run", async () => {
    await withoutPython(() => expect(shell("rm -f notes.txt && ls -r")).resolves.toBeUndefined())
  })
})
