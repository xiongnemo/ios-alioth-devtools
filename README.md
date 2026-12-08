English | [中文](README.zh.md)

# iOS alioth devtools

Development tools for [hakios-alioth](https://github.com/xiongnemo/hakios-alioth) -- iOS 16.5 on the Redmi K40 /
POCO F3 / Xiaomi Mi 11X -- all built from source by GitHub Actions on macOS: every push builds them (the run's
artifacts), and a tag `v<n>` publishes them on [Releases](https://github.com/xiongnemo/ios-alioth-devtools/releases).

| Tool | Release file |
|---|---|
| [debugserver](#debugserver): LLVM's debugserver for iOS arm64 | `debugserver-<llvm version>-ios-arm64.tar.gz` |
| [Metal test shaders](#metal-test-shaders), compiled by Apple's Metal compiler | `alioth-tests.metallib` |
| [Flutter Check](#flutter-check): a Flutter app that checks Flutter's renderer on the device | `FlutterCheck.ipa` |

## debugserver

LLVM's `lldb/tools/debugserver` (`llvmorg-19.1.7` by default) as an iOS 14+ arm64 program, signed ad hoc with the
entitlements in `debugserver/entitlements.plist`. `debugserver/build.sh` compiles it file by file, without LLVM's
CMake.

- It is LLVM's "debugserver-nonui": it attaches to running processes (`--attach=<pid>`, `--waitfor=<name>`) and starts
  plain programs; it does not ask SpringBoard / FrontBoard to launch apps (that takes Apple's private headers). To
  debug an app's start, `--waitfor` first, then open the app.
- The public iPhoneOS SDK lacks some headers debugserver includes (`mach/mach_vm.h` is a single `#error`;
  `sys/ptrace.h`, `libproc.h`, `sys/proc_info.h`, `bsm/audit_session.h` and MIG's `mach/mach_exc.defs` are missing),
  while iOS's libSystem has the functions behind them. The build takes those files from the runner's macOS SDK; they
  are not in this repository or in the artifact.
- Use (as root on the phone):

  ```
  debugserver 0.0.0.0:7777 --attach=<pid>
  debugserver 0.0.0.0:7777 --waitfor=<process name>
  ```

- On the computer, LLVM 19's lldb (Debian's `lldb-19`, say). Unpack that iOS version's dyld shared cache first and
  give it to lldb as the sysroot:

  ```
  ipsw dyld extract dyld_shared_cache_arm64 --all -o ~/ios-sysroot/16.5-20F66      # once, about 3 GB
  lldb-19
  (lldb) platform select remote-ios --sysroot ~/ios-sysroot/16.5-20F66
  (lldb) gdb-remote <phone address>:7777
  ```

  Without a sysroot lldb reads every system library from the process's memory over the network and takes minutes.
- Tried on the port (iOS 16.5 20F66): attaching to an app, listing threads, a backtrace with symbols, reading
  registers, `expr (int)getpid()`, detach. The port's kernel gives no writable and executable pages (debugserver makes
  the kernel log a CODE SIGNING line); lldb works around that.

## Metal test shaders

`metal/*.metal` compiled by Xcode's Metal compiler into a `.metallib` (`-std=metal3.0`, iOS 16 or later), and also as
`.ll` (AIR as text) for comparing against the layer that translates AIR. Apple's compiler is not in the artifacts,
only what it made of our shaders. Each function in `alioth-tests.metal` tests one thing whose result is easy to
compute on the CPU:

- drawing: `v_fullscreen` (a full-screen triangle from the vertex index alone), `v_colored`, `f_color`, `f_solid`,
  `f_texture`
- clip distances: `v_clip1` (one `[[clip_distance]]`: the left half clipped), `v_clip2` (two: only the top right
  quarter left)
- compute: `k_iota`, `k_add`, `k_gradient` (a gradient into a texture of any format: format conversion on writes),
  `k_reduce` (threadgroup memory, a barrier, atomic adds), `k_constants` (function constants 0 / 1)
- for when `k_gradient` is wrong (v2 on): `k_sizes` / `k_sizes_rw` / `k_sizes_ro`, `k_gradient_n`, `k_gradient16`,
  `k_store_uint`

[System Check](https://github.com/xiongnemo/ios-system-check)'s Metal tab uses the v3 release's `alioth-tests.metallib`.

## Flutter Check

`flutter/` is a Flutter app (`com.anzupop.ios.fluttercheck`) that checks whether Flutter's own renderer draws
correctly on the device. On an iPhone Flutter draws only through Impeller on Metal (there is no OpenGL backend; with
no Metal device the engine stops the app), so it is also a real Metal client. It runs as soon as it opens; the results
are on the screen and in the app's `Documents/fluttercheck.log` (one line per check: `PASS`/`FAIL`, name, details,
then `done`):

- `frames`: a moving scene for 5 seconds, frames per second and raster time from Flutter's FrameTiming
- `tree`: the widget tree read back (`RenderRepaintBoundary.toImage`): stripes, the right half under a
  `BackdropFilter` blur
- `shapes`, `layers`: rectangles, circles, a clip path, a linear gradient, translucent layers, drawn into off-screen
  pictures and compared pixel by pixel
- `shader`: the app's own fragment shader (`shaders/quarters.frag`, compiled by impellerc at build time), four colours
  in four quarters, to check orientation
- `blur`: whether a Gaussian blur's edge goes from dark to light
- `image`: a small pixel image drawn enlarged, then PNG-encoded, decoded and read back
- `text`: Latin and Chinese text in the system font, with dark strokes and anti-aliased edges

Install `FlutterCheck.ipa` on the port like any other IPA: in the `apps` folder of the package the kit's `assemble`
made (installed at every boot), or with the **IPA Installer** app on the phone. It is signed ad hoc, not by Apple.

## Build

These are the scripts GitHub Actions runs on macOS; they need Xcode:

```
bash debugserver/build.sh      # build/debugserver/
bash metal/build.sh            # build/metal/  (from Xcode 26 the Metal compiler is a separate download:
                               #  the script runs xcodebuild -downloadComponent MetalToolchain)
bash flutter/build.sh          # build/flutter/  (flutter on the PATH; flutter create makes the iOS project around
                               #  the Dart code and the shader)
```

`build.yml` builds debugserver and the shaders on every push; `flutter.yml` builds Flutter Check (Flutter's stable
channel) on pushes that change `flutter/`. A tag `v<n>` builds all three and publishes them.

## Licence

This repository's scripts, shaders and Dart code: MIT (`LICENSE`). The debugserver built here is LLVM's code, under
LLVM's Apache-2.0 WITH LLVM-exception (`LICENSE.TXT` is in the tarball). `FlutterCheck.ipa` holds Flutter's engine
and framework, under Flutter's BSD-3-Clause licence and the notices it ships.
