// End-to-end test of the desktop build command. Heavy (about 5 min, 3 GB): run with `bun test --timeout 1800000` in desktop-app/.
import { $ } from "bun"
import { describe, expect, test } from "bun:test"
import { cpSync, existsSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import path from "node:path"
import { verify } from "./build.ts"

const build = path.join(import.meta.dir, "build")
const repo = process.env.OPENCODE_REPO ?? "https://github.com/anomalyco/opencode"
const version = readFileSync(path.join(import.meta.dir, "../host/incus.nix"), "utf8").match(/download\/v([^/]+)\//)![1]

const run = (args: string[], env: Record<string, string> = {}) =>
  $`${build} ${args}`.env({ ...process.env, ...env }).nothrow().quiet()

describe("desktop build", () => {
  const out = mkdtempSync(path.join(tmpdir(), "desktop-out-"))
  const app = path.join(out, "OpenCode.app")

  test("builds the Control Space's OpenCode version into a verified macOS 12 archive", async () => {
    const result = await run(["--arch", "apple-silicon", "--out", out])
    expect(result.exitCode).toBe(0)

    const archive = path.join(out, `OpenCode-${version}-macos12-arm64.tar.gz`)
    expect(existsSync(archive)).toBe(true)
    await $`tar -xzf ${archive} -C ${out}`

    expect(verify(app, "arm64")).toEqual({ lsMinimum: "12.0", electron: expect.stringMatching(/^43\./) })
    expect(readFileSync(path.join(app, "Contents/Resources/app.asar")).includes("remote-server.json")).toBe(true)
  })

  test("verification rejects an app for the wrong architecture or a newer macOS", () => {
    expect(() => verify(app, "x64")).toThrow("not built for x64")

    const newer = path.join(out, "Newer.app")
    cpSync(app, newer, { recursive: true, verbatimSymlinks: true })
    const plist = path.join(newer, "Contents/Info.plist")
    writeFileSync(plist, readFileSync(plist, "utf8").replace(/(LSMinimumSystemVersion<\/key>\s*<string>)[^<]*/, "$113.0"))
    expect(() => verify(newer, "arm64")).toThrow("needs macOS 13.0")
  })

  test("a release that needs Electron 44 fails with the pin-limit message", async () => {
    const source = mkdtempSync(path.join(tmpdir(), "opencode-electron44-"))
    await $`git -c advice.detachedHead=false clone --quiet --depth 1 --branch v${version} ${repo} ${source}`
    writeFileSync(
      path.join(source, "packages/desktop/src/main/electron44.ts"),
      'import { clipboard } from "electron"\n\nexport const items = () => clipboard.read()\n',
    )
    await $`git -C ${source} add -A && git -C ${source} -c user.name=test -c user.email=test@localhost commit --quiet -m "use an Electron 44 API" && git -C ${source} tag v99.0.0`

    const result = await run(["--arch", "arm64", "--version", "99.0.0", "--out", out], { OPENCODE_REPO: source })
    expect(result.exitCode).toBe(1)
    expect(result.stderr.toString()).toContain("OpenCode 99.0.0 needs Electron 44 or newer: the Electron 43 pin reached its limit")
    expect(existsSync(path.join(out, "OpenCode-99.0.0-macos12-arm64.tar.gz"))).toBe(false)
  })
})
