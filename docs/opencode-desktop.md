# OpenCode desktop for macOS 12: design log

Spec #13 builds an unsigned OpenCode desktop app that runs on macOS 12 Monterey by pinning Electron 43. This log records what the spike (#14) proved on 2 December 2026 and what the build (#15), install script (#16) and connection (#17) tickets follow.

## Spike setup

- OpenCode 2.2.3, the version the Control Space runs, from tag `v2.2.3` of `github.com/anomalyco/opencode`. Its desktop app is `packages/desktop`, built with Bun 1.4.4, electron-vite and electron-builder 26.15.7, and it pins Electron 44.9.1.
- Electron overridden to 43.8.13, the newest 43.x on npm (24 November 2026), in `packages/desktop`, `packages/gui-plugins` and `packages/plugin`.
- A Linux x64 container. The darwin CLI came from npm `@opencode/cli-darwin-arm64@2.2.3`, and the darwin node-pty prebuild from `@lydell/node-pty-darwin-arm64@1.2.0-beta.12`, both installed with `bun install --os=darwin --cpu=arm64`.

## Findings

1. **OpenCode 2.2.3 builds against Electron 43 with one small patch.** `bun install`, `bun run build` and `tsc -b` succeed with Electron 43. Type checking against Electron 43's types finds one incompatibility, the clipboard: OpenCode calls Electron 44's async `clipboard.read()` (returns `ClipboardItem[]`) and awaits `clipboard.writeText()`. In Electron 43, `read(format)` is synchronous and needs a format, and `writeText` returns nothing, so image paste and copy break. [`desktop-app/patches/electron-43-clipboard.patch`](../desktop-app/patches/electron-43-clipboard.patch) uses `clipboard.readImage()` and a synchronous `writeText` instead. No other package that imports `electron` (`gui-plugins`, `plugin`, `plugin-browser`) fails to type-check.
2. **OpenCode's own packaging produces the darwin app on Linux.** OpenCode's `script/pack.ts` already builds macOS with `electron-builder --mac --dir -c.mac.identity=null`. On Linux one override is needed: the prod channel's `mac.icon` is an Icon Composer `icon.icon`, which needs Xcode's `actool`, so pass `-c.mac.icon=resources/icons/icon.icns`. macOS 12 uses the ICNS anyway. electron-builder skips signing ("supported only on macOS"). Electron's plain packaging is not needed.
3. **The output passes the spec's checks** (arm64, 30 s to package, 721 MB unpacked): `LSMinimumSystemVersion` is 12.0, the Electron framework is 43.8.13 with a Mach-O minimum of 12.0, and the app binary is arm64. Mach-O minimums come from `LC_BUILD_VERSION`, readable on Linux without Apple tools.
4. **The bundled OpenCode CLI needs macOS 13.** Its Mach-O minimum is 13.0 for both `cli-darwin-arm64` and `cli-darwin-x64-baseline` 2.2.3, so the local server the app normally starts can't run on Monterey. Turning off that server is required, not optional.
5. **The app can't use a remote server instead of its own today.** The app's server list accepts other servers with a URL and password, but at launch the main process always starts the bundled CLI (`serve --service`) and shows a local-server startup error page if that fails. [`desktop-app/patches/remote-server.patch`](../desktop-app/patches/remote-server.patch) (24 lines) adds one branch: if `remote-server.json` exists in the app's data folder (`~/Library/Application Support/ai.opencode.desktop/` on macOS), the app uses its `url` and `password` as its server and starts nothing. The main process already adds the Basic `opencode:<password>` header for `127.0.0.1` and `localhost` URLs only, which fits an SSH port forward, and the server already allows the app's `oc://renderer` origin.
6. **The remote-server patch works end to end.** A Linux build of the same patched source on Electron 43 ran under Xvfb against `opencode serve --hostname 127.0.0.1 --port 4096` with `OPENCODE_SERVER_PASSWORD` set. Without the file it started `opencode-cli serve --service`. With the file it started no CLI, logged "using remote server" and loaded the server's projects and models. With a wrong password it loaded neither.
7. **Both patches are tied to 2.2.3.** OpenCode 2.4.3 (29 November 2026) still pins Electron 44.9.1 and the same clipboard calls, but its `background-service.ts` no longer has `connect`, so the remote-server patch won't apply there. The build must check that each patch applies and fail with a clear message when one doesn't.

## For the build ticket

- Use OpenCode's `packages/desktop` build: `OPENCODE_CHANNEL=prod OPENCODE_TARGET=darwin-<arch> OPENCODE_VERSION=<v> bun run build`, then `electron-builder --mac --<arch> --publish never --config electron-builder.config.ts --dir -c.mac.identity=null -c.mac.icon=resources/icons/icon.icns`, and archive `dist/mac-<arch>/OpenCode.app`.
- Put the darwin CLI at `packages/cli/dist/cli-darwin-<arch>/` (npm `@opencode/cli-darwin-arm64` or `@opencode/cli-darwin-x64-baseline`, same version) so `build.ts` bundles it, and add the darwin node-pty prebuild. The app's packaging checks refuse a missing or wrong-architecture CLI, even though the patched app never runs it.
- Apply both patches before building, and treat a failing Electron 43 type check (`tsc -b` in `packages/desktop`) as "the pin reached its limit".
- `ghostty-web` is a GitHub dependency. It downloads normally in the Personal Space. The spike's container couldn't fetch GitHub tarballs, so it used a local clone.

## Building the app

Run this in the Personal Space or on the Host, in a clone of this repo:

```sh
desktop-app/build --arch arm64          # Apple Silicon
desktop-app/build --arch x64            # Intel
desktop-app/build --arch arm64 --version 2.4.3 --out ~/builds
```

- `--arch` is required: `arm64` (or `apple-silicon`) or `x64` (or `intel`).
- `--version` defaults to the OpenCode version this repo installs in the Control Space, read from `host/incus.nix`, so the app matches the Control Space's OpenCode once the Host runs this checkout.
- The result is one unsigned archive, `~/opencode-desktop/OpenCode-<version>-macos12-<arch>.tar.gz` unless `--out` says otherwise. Copy it to the Mac over SFTP (see [sftp.md](sftp.md)).
- It needs `git`, `curl`, `tar` and `unzip`. It downloads Bun 1.4.4 into `~/.cache/opencode-desktop/` when `bun` isn't installed, and builds in that folder, which it deletes after a successful build. A build takes about 5 minutes and 3 GB of disk. It refuses to run in the Control Space, where the agents and the OpenCode server run.
- On the Host, which runs NixOS, the downloaded Bun can't run directly. The build first builds a small Linux environment from [`desktop-app/fhs.nix`](../desktop-app/fhs.nix) with Nix, using this repo's pinned nixpkgs, and runs inside it. The first run on the Host downloads about 1 GB of Nix packages; later runs reuse them, and `nix-collect-garbage` removes them. The spec first kept build tools out of the Host; on 2 December 2026 the Owner chose to allow builds there too.

The build clones the OpenCode release, pins every `electron` dependency to the newest Electron 43 on npm, applies the clipboard patch when it applies and the remote-server patch unless OpenCode already reads `remote-server.json`, and installs dependencies for Linux and the target Mac. It then type-checks OpenCode's desktop code against Electron 43, packs the app with OpenCode's own build, and checks the result: `LSMinimumSystemVersion` and the Mach-O minimums of the app and its Electron framework must be 12.0 or lower, the framework must be Electron 43.x, and both binaries must be built for the chosen architecture.

When it fails:

- **"needs Electron 44 or newer: the Electron 43 pin reached its limit"**: this OpenCode release uses Electron APIs that Electron 43 lacks. Build an older release with `--version`, or use the OpenCode web UI over the SSH port forward.
- **"remote-server.patch doesn't apply"**: OpenCode changed the code the patch touches (as 2.4.3 did). Redo the patch against that release and commit it to `desktop-app/patches/`.
- **"Electron 43 reached its end of life"** is a warning, printed on every run from January 2027: Electron 43 gets no more security fixes, so point the app only at your own Control Space or use the web UI.

The test builds the default version and a simulated release that calls an Electron 44 API. It takes about 5 minutes with a warm cache, and runs by hand, not in CI: `cd desktop-app && bun test --timeout 1800000`. Set `OPENCODE_REPO` to a local OpenCode clone to build from it instead of GitHub.

## Installing on the Mac

1. On the Mac, open the SSH port forward to the Personal Space, as [sftp.md](sftp.md) describes. Find the Personal Space's address with `incus exec control -- space list`. If you built on the Host, skip this step.
2. In ForkLift, connect to server `localhost`, port `2222`, user `root`, with your SSH key. If you built on the Host, connect to the Host itself as your Owner user instead. Copy three files to your Mac's Downloads folder:
   - the archive, `~/opencode-desktop/OpenCode-<version>-macos12-<arch>.tar.gz`;
   - the install script, `desktop-app/install-mac` from the clone of this repo you built in;
   - the connect script, `desktop-app/connect-mac` from the same clone.
3. Quit OpenCode if it's running. In Terminal, run:

   ```sh
   bash ~/Downloads/install-mac ~/Downloads/OpenCode-2.2.3-macos12-arm64.tar.gz
   ```

4. Connect the app to the Control Space before you open it, as the next section describes. Without that, the app tries to start its own server, which needs macOS 13, and shows a startup error.

The script refuses an archive that `desktop-app/build` didn't produce: the file name must be `OpenCode-<version>-macos12-<arch>.tar.gz`, it must hold only `OpenCode.app`, and the app must report that OpenCode version, bundle Electron 43, be built for that architecture and include the remote-server patch. It also refuses an Apple Silicon build on an Intel Mac. It then clears the app's extended attributes (the quarantine flag among them), signs it with an ad-hoc identity (`codesign --sign -`) and replaces `/Applications/OpenCode.app`. It replaces only an earlier macOS 12 build: if `/Applications/OpenCode.app` bundles another Electron, such as the official app, it stops and asks you to move that app yourself. It doesn't need `sudo` when your user is an administrator; otherwise it asks you to run it again with `sudo`.

An ad-hoc signature is valid only on this Mac and isn't notarized. Gatekeeper doesn't stop the app, because the script cleared the quarantine flag. Copying the installed app to another Mac brings the warnings back.

## Connecting to the Control Space

The app drives the OpenCode server in the Control Space, which listens only on the Control Space's own localhost, port 4096. It reaches it through an SSH port forward, so OpenCode stays off the internet.

1. On the Mac, open the port forward. Leave this window open while you use the app:

   ```sh
   ssh -N -J owner@your-server -L 4096:127.0.0.1:4096 root@10.150.0.3
   ```

2. Run the connect script you copied with `install-mac`, once:

   ```sh
   bash ~/Downloads/connect-mac
   ```

   It asks for the OpenCode server password. Read it on the Host with `incus exec control -- cat /etc/opencode/env`.

3. Open OpenCode from Applications.

`connect-mac` checks that an OpenCode server answers on `http://127.0.0.1:4096` and accepts the password, then writes `remote-server.json` (readable only by you) in `~/Library/Application Support/ai.opencode.desktop/`. With that file the app uses that server and password and starts no server of its own, so you don't enter the address in the app. Run `connect-mac` again when the password changes, and quit and reopen OpenCode afterwards. If port 4096 is taken on the Mac, forward another local port (`-L 4097:127.0.0.1:4096`) and run `bash ~/Downloads/connect-mac 4097`.

Sessions you start in the app run in the Control Space, so they also show in the web UI and in `opencode` in the Control Space.

### Web UI fallback

If the app won't install, launch or connect, use OpenCode's web UI over the same port forward: open <http://localhost:4096> in a browser and sign in with the user `opencode` and the same password. The web UI runs in your up-to-date browser, so it's also the safer choice once Electron 43 reaches its end of life in January 2027.

## Sources

- OpenCode v2.2.3 source: `packages/desktop/package.json`, `electron-builder.config.ts`, `script/pack.ts`, `src/main/service/background-service.ts`, `src/main/windows/security.ts` (`wireRendererHeaders`), `src/main/files/index.ts`, `packages/server/src/cors.ts`.
- Electron 43.8.13 and 44.9.1 type definitions (`electron.d.ts`, `Clipboard.read` and `writeText`).
- npm registry: `electron` 43.8.13, `@opencode/cli-darwin-arm64` 2.2.3 (30 October 2026) and 2.4.3 (29 November 2026).
- Electron 44 release notes, macOS 13 required: https://electronjs.org/blog/electron-44-0
