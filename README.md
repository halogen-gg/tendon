<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/tendon-horizontal-on-dark.svg">
  <img src="assets/tendon-horizontal-color.svg" alt="Tendon" width="420">
</picture>

<br>
<br>

**Write native Godot extensions in [Blood](https://github.com/anomalyco/blood).**

[![Tendon 1.5](https://img.shields.io/badge/Tendon-1.5-B3202F?style=flat-square)](CHANGELOG.md)
[![Godot 4.8](https://img.shields.io/badge/Godot-4.8--stable-478CBF?style=flat-square&logo=godotengine&logoColor=white)](https://github.com/godotengine/godot/releases/tag/4.8-stable)
[![Blood 0.0.23](https://img.shields.io/badge/Blood-0.0.23-B3202F?style=flat-square)](https://github.com/anomalyco/blood/releases/tag/v0.0.23)
[![Windows and Linux, x86-64](https://img.shields.io/badge/Windows%20%7C%20Linux-x86--64-6E7681?style=flat-square)](#platforms)
[![License: MIT](https://img.shields.io/badge/license-MIT-6E7681?style=flat-square)](LICENSE)

[Try it](#try-it) ·
[How it works](#how-it-works) ·
[Building](#building) ·
[Platforms](#platforms)

</div>

---

Godot loads native code through GDExtension, a C interface. Most people reach it from C++ or Rust.
Tendon is a way to reach it from Blood: you write a node as a Blood type, build a `.dll` or `.so`,
and Godot loads it like any other extension. There's no engine fork and no interpreter in between.

The first Godot SDK written entirely in Blood, with no C.<sup>[1](#first)</sup>

## Try it

The [latest release](https://github.com/halogen-gg/tendon/releases/latest) has small games to download and run. To
write your own node, set up the [toolchain](#building), then follow
[Your first node](docs/getting-started.md).

> [!WARNING]
> You can write a small 2D or 3D game with Tendon 1.5. Blood itself is pre-alpha, so expect sharp edges there.
> Read the [known limits](docs/support.md#limits) first.

## A node in Blood

```blood
/// What each Greeter node remembers. The values here are the defaults in the inspector.
@derive(Copy)
pub struct Greeter {
    times: i64 = 1
}

pub fn Greeter.new() -> Greeter { Greeter { } }

/// Godot calls this when the node enters the scene. `me` is the node itself.
pub fn Greeter.ready(mut g: Greeter, me: godot.Label) needs { godot.Godot } {
    greet_with(g, me, "Godot")
}

priv fn greet_with(g: Greeter, me: godot.Label, who: str) needs { godot.Godot } {
    let text = ""
    let i: i64 = 0
    while i < g.times { text.push("Hello, $who!\n"); i += 1 }
    me.set_text(text)
    let _ = me.as_object().emit_signal("greeted", [godot.Variant.Text { value: who.clone() }])
}
```

[Your first node](docs/getting-started.md) builds this and runs it.
[`examples/sparks`](examples/sparks) is a whole small game:

<img src="assets/sparks.png" alt="Sparks: a red bead among drifting stones and yellow sparks" width="640">

[`examples/lanterns`](examples/lanterns) is one in 3D:

<img src="assets/lanterns.png" alt="Lanterns: a red walker on a lift between floating islands with lit lanterns" width="640">

[`examples/switchboard`](examples/switchboard) is a puzzle made of buttons and labels. Its levels and saved scores are
resources written in Blood:

<img src="assets/switchboard.png" alt="Switchboard: a grid of lit and dark lamps next to the move count, par and best score" width="640">

[`examples/starlings`](examples/starlings) is the largest: lead up to 2,000 birds home before dark. Each bird is a node, where they
fly is worked out on another thread, and the sound of their wings is made in Blood:

<img src="assets/starlings.png" alt="Starlings: a large flock of dark birds at sunset, and a tree where some have settled" width="640">

## How it works

- **Generated bindings.** Godot can dump its whole API as JSON. A generator written in Blood turns
  that into bindings, and [lists everything it can't support](sdk/generated/SUPPORTED.md) instead of
  skipping it quietly.
- **A checked C ABI.** Struct layouts are compared against a C compiler, not assumed.
- **Safe handles on top.** The raw interface stays separate from the wrappers you use, which keep
  track of who owns each object and which thread may touch it.
- **Speed.** The goal is to beat the same extension written in C on real work, without giving up crash
  protection. We aren't there yet: with the SDK, a scene full of moving nodes takes 1.3 to 2.1 times as
  long as in handwritten C. That is 1.7 to 3.2 times as fast as GDScript.
  [The numbers](docs/benchmarks/README.md) are public either way.

The generator, the SDK and the example games are all written in Blood. Python and shell only run
the checks.

## Building

You need Python 3.12 or newer and Clang 16 or newer. Setup builds the pinned compiler and downloads
Godot into `.toolchain/` and leaves the rest of your system alone.

**Linux**

```sh
tools/setup-linux.sh
python3 tools/setup_godot.py --templates
python3 tools/setup_godot.py --templates --godot 4.7
python3 tools/gate.py --quick
```

**Windows**

```powershell
pwsh tools/setup-windows.ps1
python tools/setup_godot.py --templates
python tools/setup_godot.py --templates --godot 4.7
python tools/gate.py --quick
```

`gate.py` checks, tests, lints and builds everything. It regenerates the bindings, loads the example
node into Godot, and misuses it on purpose, in the editor's Godot and as an exported game. Random input goes to
the generator and to the example classes, from fixed seeds. It also runs a test that is meant to fail, to make sure
failures get noticed.

## Platforms

| | Target |
|---|---|
| **Windows** | Windows 11, x86-64, native (WSL doesn't count) |
| **Linux** | Ubuntu 24.04, x86-64 |
| **Godot** | 4.8-stable, or 4.7.2-stable [with `--godot 4.7`](docs/getting-started.md#godot-47) |
| **Blood** | 0.0.23, with [our patches](patches/blood), which setup applies |

The CPU needs AVX2. macOS, ARM and other Godot versions don't work yet. [Versions, limits and upgrading](docs/support.md)
has the details.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) says how to set up and what to know. Questions and bugs go in the
[issues](https://github.com/halogen-gg/tendon/issues).

## License

[MIT](LICENSE). [docs/licenses.md](docs/licenses.md) lists everything else that ends up in a game. Tendon isn't
affiliated with the Godot Foundation or the Blood project.

<sub id="first">1. As far as searches of GitHub and the web on 24 December 2026 show. C is used in Tendon's tests, to
check the C interface and to compare speed.</sub>
