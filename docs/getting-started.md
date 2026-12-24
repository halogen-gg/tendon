# Your first node in Blood

You need a checkout of this repo with the [toolchain](toolchain.md) installed. This says what is missing:

```sh
python tools/tendon.py doctor
```

## Build and run an example

[`examples/hello`](../examples/hello) is one node with a property, a method and a signal.

```sh
python tools/tendon.py build examples/hello
```

Open `examples/hello/project` in Godot 4.8 and press Play. [`examples/sparks`](../examples/sparks) is a
whole small game: steer with the arrow keys or a gamepad, collect sparks, mind the stones.

**Close Godot before you build, and open it again afterwards.** Godot loads a library once per run. On
Windows it also keeps the file locked, and the build tells you so.

## What is in an extension

| File | |
|---|---|
| `package.blood` | The name of the package and what it uses |
| `nodes.json` | What Godot should see: classes, properties, methods, signals |
| `src/*.blood` | Your code |
| `src/entry.blood` | Written by `build` from `nodes.json`. Don't edit it |
| `project/` | The Godot project. `build` puts `tendon.gdextension` and the library in it |

To start your own, copy `examples/hello`, change the name in `package.blood`, `nodes.json` and the
`namespace` lines, and add the folder to `workspace.blood`.

## A node

```blood
@derive(Copy)
pub struct Greeter {
    times: i64 = 1
}

pub fn Greeter.new() -> Greeter { Greeter { } }

pub fn Greeter.ready(mut g: Greeter, me: godot.Label) needs { godot.Godot } {
    me.set_text("Hello, Godot!")
}
```

- The struct holds what the node remembers, and its default values are the ones in the inspector. It
  has to be `Copy`, so no `str` or `Vec` in it. Handles such as `godot.Label` are fine.
- `me` is the node itself. `needs { godot.Godot }` lets a function use the engine.
- A class has its own methods only. For what it inherits, go up with `me.as_node()`,
  `me.as_canvas_item()` or `me.as_object()`. To go down, `godot.Label.cast(object)` gives a label or nothing.

### nodes.json

| Key | |
|---|---|
| `name`, `parent` | The class in Godot and what it extends |
| `state` | The Blood struct, with its namespace |
| `callbacks` | Any of `enter_tree`, `ready`, `process`, `physics_process`, `exit_tree` |
| `properties` | `name` is also the field. Types: `bool`, `int`, `float`, or a value type like `Vector2` or `Color`. Numbers can have a `range` |
| `methods` | Up to 8 `arguments`, and `returns`. Also takes `String`, and a class name for objects |
| `signals` | Emit with `me.as_object().emit_signal("name", [...])` |

### Things to know

- If a callback fails, for example by reading past the end of a list, it stops, Godot logs why, and the
  node is as it was before the callback.
- While a node is running, nobody can call it, itself included. Use `call_deferred` for that.
- Arrays and dictionaries are copies. Change one, then set it back, as with
  `let p = line.get_points()` and `line.set_points(p)`.
- Keep a `RefCounted` object longer than one callback with `keep()`, and give it back with `release()`.

[Decision 4](decisions/0004-nodes.md) explains why, and lists what isn't supported yet.

## Export

```sh
python tools/setup_godot.py --templates                      # once, a 1.3 GB download
python tools/tendon.py export examples/sparks --to build/sparks
```

The folder holds the game, its data and the library. They have to stay together. Export on the system
you build for; there is no cross-building.

## Supported targets

Godot 4.8 with single precision, on x86-64 Windows 11 or Ubuntu 24.04, with a CPU that has AVX2. The
descriptor and the extension itself refuse anything else, and say what they expected.
