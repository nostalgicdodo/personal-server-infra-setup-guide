// Builds the OpenCode desktop app for macOS 12 on Electron 43 and verifies the result. Run through ./build.
import { $ } from "bun"
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { homedir } from "node:os"
import path from "node:path"
import { parseArgs } from "node:util"

const ELECTRON_MAJOR = 43
const ELECTRON_END_OF_LIFE = new Date("2027-01-01T00:00:00Z")
const MIN_MACOS = "12.0"
const PATCH_BASE = "2.2.3"
const ARCHES = { arm64: "arm64", "apple-silicon": "arm64", x64: "x64", intel: "x64" } as const
const CLI_PACKAGES = { arm64: "cli-darwin-arm64", x64: "cli-darwin-x64-baseline" } as const
const MACHO_CPU = { arm64: 0x0100000c, x64: 0x01000007 } as const

type Arch = keyof typeof CLI_PACKAGES

class BuildError extends Error {}

const fail = (message: string): never => {
  throw new BuildError(message)
}

const step = (message: string) => console.log(`\n==> ${message}`)

export const DEFAULT_REPO = "https://github.com/anomalyco/opencode"

const repoRoot = path.resolve(import.meta.dir, "..")
const patchDir = path.join(import.meta.dir, "patches")

export function controlSpaceVersion() {
  const nix = readFileSync(path.join(repoRoot, "host/incus.nix"), "utf8")
  return nix.match(/opencode\/releases\/download\/v([^/]+)\//)?.[1] ?? fail("can't find the Control Space's OpenCode version in host/incus.nix")
}

function parse() {
  const { values } = parseArgs({
    options: {
      version: { type: "string" },
      arch: { type: "string" },
      out: { type: "string", default: path.join(homedir(), "opencode-desktop") },
    },
  })
  const arch = ARCHES[values.arch as keyof typeof ARCHES]
  if (!arch) fail("pass --arch arm64 (Apple Silicon) or --arch x64 (Intel)")
  return {
    version: values.version ?? controlSpaceVersion(),
    arch,
    out: path.resolve(values.out!),
    repo: process.env.OPENCODE_REPO ?? DEFAULT_REPO,
  }
}

async function latestElectron() {
  const response = await fetch("https://registry.npmjs.org/-/package/electron/dist-tags")
  if (!response.ok) fail(`can't read Electron releases from npm (HTTP ${response.status})`)
  const tags = (await response.json()) as Record<string, string>
  return tags[`${ELECTRON_MAJOR}-x-y`] ?? fail(`npm has no Electron ${ELECTRON_MAJOR} release`)
}

function packageJsons(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    if (entry.name === "node_modules" || entry.name.startsWith(".")) return []
    const full = path.join(dir, entry.name)
    if (entry.isDirectory()) return packageJsons(full)
    return entry.name === "package.json" ? [full] : []
  })
}

function pinElectron(source: string, electron: string) {
  for (const file of packageJsons(source)) {
    const pkg = JSON.parse(readFileSync(file, "utf8"))
    let changed = false
    for (const field of ["dependencies", "devDependencies", "optionalDependencies"]) {
      if (pkg[field]?.electron) {
        pkg[field].electron = electron
        changed = true
      }
    }
    if (file === path.join(source, "package.json")) {
      pkg.overrides = { ...pkg.overrides, electron }
      changed = true
    }
    if (changed) writeFileSync(file, JSON.stringify(pkg, null, 2) + "\n")
  }
}

async function applyThreeWay(source: string, patch: string) {
  return (await $`git -C ${source} apply -3 ${patch}`.nothrow()).exitCode === 0
}

async function applyPatches(source: string, version: string) {
  if (version !== PATCH_BASE) await $`git -C ${source} fetch --quiet --depth 1 origin tag v${PATCH_BASE}`.nothrow()

  if (await applyThreeWay(source, path.join(patchDir, "electron-43-clipboard.patch"))) {
    console.log("applied electron-43-clipboard.patch")
  } else {
    await $`git -C ${source} reset --quiet --hard`
    console.log("electron-43-clipboard.patch doesn't apply; the Electron 43 type check decides")
  }

  const background = path.join(source, "packages/desktop/src/main/service/background-service.ts")
  if (existsSync(background) && readFileSync(background, "utf8").includes("remote-server.json")) {
    console.log("OpenCode already reads remote-server.json; remote-server.patch not needed")
    return
  }
  if (!(await applyThreeWay(source, path.join(patchDir, "remote-server.patch"))))
    fail(
      `remote-server.patch doesn't apply to OpenCode ${version}; its conflicts are marked in ${background}. ` +
        "Resolve them there and save `git diff` of that file as the new patch (see docs/opencode-desktop.md).",
    )
  console.log("applied remote-server.patch")
}

async function typecheckAgainstElectron(source: string, version: string) {
  const desktop = path.join(source, "packages/desktop")
  const installed = JSON.parse(readFileSync(Bun.resolveSync("electron/package.json", desktop), "utf8")).version as string
  if (!installed.startsWith(`${ELECTRON_MAJOR}.`)) fail(`installed Electron is ${installed}, not ${ELECTRON_MAJOR}.x`)
  const typecheck = await $`bun run typecheck:tsc`.cwd(desktop).nothrow()
  if (typecheck.exitCode === 0) return
  if (!typecheck.stdout.toString().includes("error TS")) fail("the Electron 43 type check couldn't run (see its output above)")
  fail(
    `OpenCode ${version} needs Electron 44 or newer: the Electron ${ELECTRON_MAJOR} pin reached its limit. ` +
      "Use the OpenCode web UI over the SSH port forward instead (see docs/opencode-desktop.md).",
  )
}

async function addDarwinCli(source: string, version: string, arch: Arch) {
  const name = CLI_PACKAGES[arch]
  const dest = path.join(source, "packages/cli/dist", name)
  const tarball = path.join(source, `${name}.tgz`)
  const response = await fetch(`https://registry.npmjs.org/@opencode/${name}/-/${name}-${version}.tgz`)
  if (!response.ok) fail(`can't download @opencode/${name}@${version} from npm (HTTP ${response.status})`)
  await Bun.write(tarball, response)
  mkdirSync(dest, { recursive: true })
  await $`tar -xzf ${tarball} -C ${dest} --strip-components=1`
}

async function pack(source: string, version: string, arch: Arch) {
  const desktop = path.join(source, "packages/desktop")
  const env = { ...process.env, OPENCODE_CHANNEL: "prod", OPENCODE_TARGET: `darwin-${arch}`, OPENCODE_VERSION: version }
  await $`bun run build`.cwd(desktop).env(env)
  await $`bunx electron-builder --mac --${arch} --publish never --config electron-builder.config.ts --dir -c.mac.identity=null -c.mac.icon=resources/icons/icon.icns`
    .cwd(desktop)
    .env(env)
  const dist = path.join(desktop, "dist")
  const apps = readdirSync(dist)
    .filter((dir) => dir.startsWith("mac"))
    .flatMap((dir) => readdirSync(path.join(dist, dir)).filter((f) => f.endsWith(".app")).map((f) => path.join(dist, dir, f)))
  if (apps.length !== 1) fail(`expected one .app in ${dist}, found ${apps.length}`)
  return apps[0]
}

function plistString(file: string, key: string) {
  const text = readFileSync(file, "utf8")
  return text.match(new RegExp(`<key>${key}</key>\\s*<string>([^<]*)</string>`))?.[1] ?? fail(`${key} missing from ${file}`)
}

function versionAtMost(version: string, limit: string) {
  const [a, b] = [version, limit].map((v) => v.split(".").map(Number))
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    const diff = (a[i] ?? 0) - (b[i] ?? 0)
    if (diff !== 0) return diff < 0
  }
  return true
}

function machoSlices(file: string) {
  const data = readFileSync(file)
  const magic = data.readUInt32BE(0)
  if (magic === 0xcafebabe) {
    return Array.from({ length: data.readUInt32BE(4) }, (_, i) => {
      const offset = data.readUInt32BE(8 + i * 20 + 8)
      return machoSlice(data.subarray(offset), file)
    })
  }
  return [machoSlice(data, file)]
}

function machoSlice(data: Buffer, file: string) {
  if (data.readUInt32LE(0) !== 0xfeedfacf) fail(`${file} is not a 64-bit Mach-O binary`)
  const cpu = data.readUInt32LE(4)
  let offset = 32
  let minos: string | undefined
  for (let i = 0; i < data.readUInt32LE(16); i++) {
    const cmd = data.readUInt32LE(offset)
    if (cmd === 0x32 || cmd === 0x24) {
      const raw = data.readUInt32LE(offset + (cmd === 0x32 ? 12 : 8))
      minos = `${raw >>> 16}.${(raw >> 8) & 0xff}.${raw & 0xff}`
    }
    offset += data.readUInt32LE(offset + 4)
  }
  return { cpu, minos: minos ?? fail(`${file} has no minimum macOS version`) }
}

export function verify(app: string, arch: Arch) {
  const contents = path.join(app, "Contents")
  const plist = path.join(contents, "Info.plist")
  const lsMinimum = plistString(plist, "LSMinimumSystemVersion")
  if (!versionAtMost(lsMinimum, MIN_MACOS)) fail(`the app needs macOS ${lsMinimum}, above ${MIN_MACOS}`)

  const framework = path.join(contents, "Frameworks/Electron Framework.framework")
  const electron = plistString(path.join(framework, "Resources/Info.plist"), "CFBundleVersion")
  if (!electron.startsWith(`${ELECTRON_MAJOR}.`)) fail(`the bundled Electron is ${electron}, not ${ELECTRON_MAJOR}.x`)

  const executable = path.join(contents, "MacOS", plistString(plist, "CFBundleExecutable"))
  const binaryMinimums = [executable, path.join(framework, "Electron Framework")].flatMap((binary) =>
    machoSlices(binary).map((slice) => {
      if (slice.cpu !== MACHO_CPU[arch]) fail(`${path.basename(binary)} is not built for ${arch}`)
      if (!versionAtMost(slice.minos, MIN_MACOS)) fail(`${path.basename(binary)} needs macOS ${slice.minos}, above ${MIN_MACOS}`)
      return slice.minos
    }),
  )
  return { lsMinimum, electron, binaryMinimums }
}

async function main() {
  const { version, arch, out, repo } = parse()
  const work = path.join(homedir(), ".cache/opencode-desktop", `${version}-${arch}`)
  const source = path.join(work, "opencode")
  rmSync(work, { recursive: true, force: true })
  mkdirSync(work, { recursive: true })

  step(`Fetching OpenCode ${version}`)
  await $`git -c advice.detachedHead=false clone --quiet --depth 1 --branch v${version} ${repo} ${source}`.nothrow().then((r) => {
    if (r.exitCode !== 0) fail(`can't fetch OpenCode ${version} (tag v${version}) from ${repo}`)
  })
  const packageManager = JSON.parse(readFileSync(path.join(source, "package.json"), "utf8")).packageManager as string
  if (packageManager !== `bun@${Bun.version}`) console.log(`note: OpenCode ${version} expects ${packageManager}, running bun ${Bun.version}`)

  const electron = await latestElectron()
  step(`Patching OpenCode and pinning Electron ${electron}`)
  await applyPatches(source, version)
  pinElectron(source, electron)

  step("Installing dependencies")
  await $`bun install --os=linux --os=darwin --cpu=${process.arch} --cpu=${arch}`.cwd(source)

  step(`Type-checking against Electron ${ELECTRON_MAJOR}`)
  await typecheckAgainstElectron(source, version)

  step(`Building the macOS ${arch} app`)
  await addDarwinCli(source, version, arch)
  const app = await pack(source, version, arch)

  step("Verifying the app")
  const checked = verify(app, arch)
  console.log(`minimum macOS ${checked.lsMinimum} (binaries ${checked.binaryMinimums.join(", ")}), Electron ${checked.electron}, ${arch}`)

  mkdirSync(out, { recursive: true })
  const archive = path.join(out, `OpenCode-${version}-macos12-${arch}.tar.gz`)
  await $`tar -C ${path.dirname(app)} -czf ${archive} ${path.basename(app)}`
  rmSync(work, { recursive: true, force: true })
  step(`Built ${archive}`)
}

function warnEndOfLife() {
  if (new Date() >= ELECTRON_END_OF_LIFE)
    console.warn(
      `\nWARNING: Electron ${ELECTRON_MAJOR} reached its end of life in January 2027 and gets no more security fixes. ` +
        "Point the app only at your own Control Space, or use the OpenCode web UI instead.",
    )
}

if (import.meta.main) {
  try {
    await main()
  } catch (error) {
    console.error(`\nbuild failed: ${error instanceof BuildError ? error.message : error}`)
    process.exitCode = 1
  } finally {
    warnEndOfLife()
  }
}
