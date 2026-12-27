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
[`examples/lanterns`](../examples/lanterns) is one in 3D, and [`examples/switchboard`](../examples/switchboard) shows
buttons, levels kept as resources and a saved score file. [`examples/starlings`](../examples/starlings) is the largest, with
2,000 birds, [jobs](#jobs), [lists of nodes](#lists-of-nodes) and [its own sound](#callbacks-on-other-threads).

**Close Godot before you build, and open it again afterwards.** Godot loads a library once per run. On
Windows it also keeps the file locked, and the build tells you so.

### Building while the editor is open

```sh
python tools/tendon.py build examples/hello --reload
```

An open editor loads this build when you go back to its window. Restart it once after the first one. From then on
each build with `--reload` is enough. A game that is running keeps the build it started with, so play it again.

Nodes in open scenes keep their saved properties. Anything else they remember starts over
([the details](decisions/0007-reload.md)). Each of these builds changes `tendon.gdextension`, so build once without `--reload`
before you commit.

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
| `callbacks` | Godot's overridable methods without the underscore, such as `ready`, `process`, `input` or `draw`. See below |
| `properties` | `name` is also the field. Types: `bool`, `int`, `float`, or a value type like `Vector2` or `Color`. For text, lists and objects see below. Numbers can have a `range` |
| `methods` | Up to 8 `arguments`, and `returns`. Also takes `String`, `StringName` and `NodePath` (all three are a `str` in Blood), `Array`, [`Array[int]`](#arrays-that-say-what-they-hold), `Dictionary`, [`Dictionary[String, int]`](#dictionaries-that-say-what-they-hold), packed arrays, `Variant` for any value, and a class name for objects, also [one of yours](#your-own-classes-as-types) |
| `lists` | Lists of nodes to remember, with `name` and `type`. See below |
| `functions` | Not in a class, but next to `classes`. See [Using your other classes](#using-your-other-classes) |
| `signals` | Emit with `me.as_object().emit_signal("name", [...])` |

### Text, lists and objects as properties

A Blood struct can't hold these, so Godot keeps the value and it isn't a field. The type can be `String`,
`StringName`, `NodePath`, `Array`, [`Array[int]`](#arrays-that-say-what-they-hold), `Dictionary`, [`Dictionary[String, int]`](#dictionaries-that-say-what-they-hold), a packed array, any `Resource` or `Node` class, also one of yours, or `Variant` for any value. `build` writes two functions for
each into `src/properties.blood`:

```blood
pub fn Level.finish(mut l: Level, me: godot.Resource) needs { godot.Godot } {
    Level.set_title(me, "${Level.title(me)} (done)")
}
```

| Extra key | For | In the inspector |
|---|---|---|
| `default` | `String` | What it starts with. The other types start empty |
| `choices` | `int`, `String` | A menu, from `"Easy,Normal,Hard"` |
| `files` | `String` | A file picker, from `"*.txt,*.json"` |

Getting a list copies all of it. For a part of a large one, ask the object. This works for any property that a script
could read, also of other nodes:

| | |
|---|---|
| `me.as_object().property_len("loot")` | How many items an array, packed array or dictionary has |
| `me.as_object().property_item("loot", 5)` | One item of an array or packed array, or `.None` |
| `me.as_object().property_entry("info", key)` | The value for one key of a dictionary, or `.None`. The key is a `godot.Variant` |

If a callback fails, changes to these values stay, unlike changes to the struct.

A `Variant` starts as null, and the inspector lets you choose its type. In Blood it's a `godot.Variant`:

```blood
pub fn Chest.add(mut s: Chest, me: godot.Node2D, item: i64) needs { godot.Godot } {
    let items: Vec<godot.Variant> = match move Chest.inside(me) { .Array { value } => value, _ => [] }
    items.push(godot.Variant.Int { value: item })
    Chest.set_inside(me, godot.Variant.Array { value: items })
}
```

Blood can't read a `Callable` or a `Signal`. The property keeps one that a script put there, but if Blood reads it and stores
it again, it becomes null.

A `NodePath` lets you choose a node in the inspector. In Blood it's text, which `get_node_or_null` takes:

```blood
pub fn Sign.follow(mut s: Sign, me: godot.Node2D) -> Option<godot.Node> needs { godot.Godot } { me.as_node().get_node_or_null(Sign.way(me)) }
```

A packed array of numbers, vectors or colors is quick to read and store, also a small one, because Blood doesn't ask Godot
for it. So a script's `_get` and `_set` aren't called for that.

### Lists of nodes

The struct can hold one node, such as a `godot.Node2D`, but not a list of them. For that, name the list in nodes.json:

```json
"lists": [{ "name": "birds", "type": "Node2D" }]
```

`build` writes `Flock.birds(me)` and `Flock.set_birds(me, list)` into `src/properties.blood`:

```blood
/// Remembers the children it has now.
pub fn Flock.gather(mut f: Flock, me: godot.Node2D) -> i64 needs { godot.Godot } {
    let found: Vec<godot.Node2D> = []
    for child in me.as_node().get_children(false) {
        if godot.Node2D.cast(child.as_object()) is .Some(bird) { found.push(bird) }
    }
    Flock.set_birds(me, found)
    found.len().to_i64()
}
/// Moves those that are still there.
pub fn Flock.fly(mut f: Flock, me: godot.Node2D, by: godot.Vector2) -> i64 needs { godot.Godot } {
    for bird in Flock.birds(me) {
        if bird.is_alive() { bird.translate(by); f.moved += 1 }
    }
    f.moved
}
```

With 10,000 nodes, that moves them about 20% faster on Windows and 30% on Linux than getting and casting the children in every
frame.

- The type is any class that is a `Node`, also [one of yours](#your-own-classes-as-types). Then every node is checked when you
  store the list, which costs time in a large one. Reading it costs the same.
- Godot and scripts don't see the list, and it isn't saved. It starts empty, also in a duplicate of the node.
- A node in it can be freed. It stays in the list, and `is_alive()` is false then.
- You get a copy. Change it, then set it back. If a callback fails, a list that it has set stays.

### Arrays that say what they hold

As in GDScript, a type can be `Array[int]`, `Array[String]`, `Array[Vector2]` or `Array[Node2D]`, also with one of your classes:

```json
{ "name": "friends", "type": "Array[TendonCat]" }
```

In Blood that's a `Vec` of the type, here `Vec<godot.Node2D>`. This passes on a list, and then counts what comes back:

```blood
    let cats = Shelf.call_same_friends(shelf, [friend])
```

- [The puzzle game](../examples/switchboard) keeps its puzzles in an `Array[Puzzle]`, which you fill and sort in the inspector.
- It works for properties, signals, jobs, and the arguments and results of methods.
- The inspector only offers what fits. In a script, `shelf.friends` is an `Array[TendonCat]`.
- A script or scene can also pass a plain array if every item fits. Godot's usual rules apply, so an `int` fits an `Array[float]`.
  If an item doesn't fit, the error names its place, your code isn't called, and a property keeps its old value.
- An array with the right type is shared with the script that stores it in a property, as in GDScript. A plain one is copied.
- An empty place in a list of objects is an object for which `is_alive()` is false.
- Emit a signal as always, with `godot.Variant.Array`. Tendon gives the list its type, and ends the callback if an item doesn't fit.
- It can hold any type that a property can have, but not another typed array or dictionary. In a job it can hold numbers, text and value types.

For many numbers, a packed array is still much quicker.

### Dictionaries that say what they hold

The same goes for `Dictionary[String, int]`: first the type of the keys, then that of the values.
[The puzzle game](../examples/switchboard) keeps the best score of each puzzle in one:

```json
{ "name": "best", "type": "Dictionary[String, int]" }
```

In Blood that's a `std.OrderedMap`, here `std.OrderedMap<str, i64>`. It keeps Godot's order, also after you remove an entry.

```blood
    let all = Scores.best(scores)
    all.insert(title.clone(), moves)
    Scores.set_best(scores, all)
```

- Everything said above about arrays goes for dictionaries too. The error names the key of an entry that doesn't fit.
- Keys can be text, numbers, `bool`, and value types such as `Vector2i`, but not objects.
- Values can be what an array can hold, and also `Variant` for any value.
- If a plain dictionary has two keys that become the same, such as `1` and `1.0` for an `int`, that's an error.
- In a job, the values can be numbers, text and value types.
- `all.get(title) ?? 0` reads a value, or 0 if there is none. `keys()`, `values()` and `entries()` return lists.

### Your own classes as types

Where nodes.json takes a class of Godot's, it also takes one of yours. In [the bird game](../examples/starlings), each evening
leads to the next one:

```json
{ "name": "next", "type": "Evening" }
```

- It works for properties, lists, signals, and the arguments and results of methods. The order of the classes doesn't matter.
- Godot knows the class: the inspector offers only an `Evening`, and a script that passes something else gets an error.
- In Blood it's the class of Godot's that yours extends, here `Option<godot.Resource>`, as with `me`.
- If your code stores or returns an object of another class there, that logs an error and ends the callback.

### Using your other classes

With `"functions": true` at the top of nodes.json, before `"classes"`, `build` also writes functions with which your classes
use each other. From [the bird game](../examples/starlings):

```blood
        let birds = Evening.birds(evening)
        Flock.set_roost(flock, Evening.roost(evening))
        Flock.set_wind(flock, Evening.wind(evening))
        Flock.call_fill(flock, birds, birds + Evening.seconds(evening))
```

| | |
|---|---|
| `Flock.wind(flock)`, `Flock.set_wind(flock, wind)` | A property that is a number, `bool` or value type. For text, lists and objects you have these anyway |
| `Starling.make()` | A new node, resource or other object, as the class of Godot's that it extends. Add a node to the scene, or free it |
| `Flock.call_fill(flock, 600, 7)` | Calls the method `fill` of that node. `Flock.fill` is the function you wrote |

- They take what `cast` gives you: a `godot.Node2D` for a class that extends `Node2D`. `Flock.wind` then checks that it is a
  `Flock`, or a class that extends it.
- Inside a class, use the field for its own values: `f.wind`, not `Flock.wind(me)`. A node can't call itself while it runs.
- After a mistake, your callback stops, Godot logs why, and its changes to the struct are undone. Mistakes are another class, a
  freed node, a node that is already running, a method that fails, and a class that can't be made.
- For later, there is still `flock.as_object().call_deferred("stop")`. Use that if the other node may be the one that called you.
- A child is used with the functions of its parent, such as `Creature.health(dragon)`. `Creature.call_power(dragon)` reaches the
  child's own version of `power`.
- All states have to be in one namespace. A game that already has a function with one of these names gets an error when it is built.

### Resources

A class can extend `Resource`. Godot saves and loads its properties in `.tres` and `.res` files, and it is
freed with its last reference. `probes/nodes/src/level.blood` is a complete one. `ResourceLoader.load` and
`load_threaded_request` both work.

### Callbacks

The function gets what Godot passes, after the state and the node, and returns what Godot expects.

| Extends | Callbacks |
|---|---|
| Any node | `enter_tree`, `ready`, `process`, `physics_process`, `exit_tree`, `input`, `shortcut_input`, `unhandled_input`, `unhandled_key_input` |
| `CanvasItem` | `draw` |
| `Control` | `gui_input`, `has_point`, `get_minimum_size`, `get_maximum_size`, `get_tooltip`, `make_custom_tooltip`, `get_cursor_shape`, `get_drag_data`, `can_drop_data`, `drop_data`, `structured_text_parser`, `get_tooltip_auto_translate_mode_at` |
| `BaseButton`, `Range` | `pressed`, `toggled`; `value_changed` |
| `Window` | `get_contents_minimum_size` |
| `CollisionObject2D` | `input_event`, `mouse_enter`, `mouse_exit`, `mouse_shape_enter`, `mouse_shape_exit` |
| `CollisionObject3D` | `input_event`, `mouse_enter`, `mouse_exit` |
| `RigidBody2D`, `RigidBody3D` | `integrate_forces` |
| `TileMapLayer` | `use_tile_data_runtime_update`, `tile_data_runtime_update`, `update_cells` |
| `SkeletonModifier3D` | `process_modification_with_delta`, `skeleton_changed`, `validate_bone_names` |
| `SkeletonModification2D` | `setup_modification`, `execute` |
| `AnimationMixer` | `post_process_key_value` |
| `AnimationNode` | `process`, `get_child_nodes`, `get_parameter_list`, `get_parameter_default_value`, `is_parameter_read_only`, `has_filter` |
| `Texture2D` | `get_width`, `get_height`, `get_image`, `get_format`, `get_mipmap_count`, `has_alpha`, `has_mipmaps`, `is_pixel_opaque`, `draw`, `draw_rect`, `draw_rect_region` |
| `CodeEdit` | `request_code_completion`, `filter_code_completion_candidates`, `confirm_code_completion` |
| `SyntaxHighlighter` | `get_line_syntax_highlighting`, `clear_highlighting_cache`, `update_cache` |
| `GraphEdit`, `GraphNode` | `is_in_input_hotzone`, `is_in_output_hotzone`, `get_connection_line`, `is_node_hover_valid`; `draw_port` |
| Nodes with `"tool": true` | `get_configuration_warnings` |
| `AudioStream`, `AudioEffect` | `instantiate_playback`, `get_length`; `instantiate`. The sound itself is [below](#callbacks-on-other-threads) |
| `MultiplayerPeerExtension`, `PacketPeerExtension`, `StreamPeerExtension` | `put_packet`, `get_packet`, `poll`; `put_data`, `get_data` |
| `ResourceFormatLoader`, `ResourceFormatSaver`, `ImageFormatLoaderExtension` | `load`, `save`, `load_image` |

These are only the ones games use most. All of Godot's overridable methods work, and
[SUPPORTED.md](../sdk/generated/SUPPORTED.md) lists them. An enum arrives as its Blood type, such as
`godot.ImageFormat`, a `StringName` or `NodePath` as a `str`, and a packed or typed array as a `Vec`.

A few methods of Godot's have raw pointers. You never see one:

| In Godot | In Blood |
|---|---|
| Bytes or sound with a length | `Vec<u8>`, `Vec<godot.AudioFrame>` |
| Room for a result | Part of what you return. `get_packet` returns `(godot.Error, Vec<u8>)`, a ray that may miss an `Option`, a list a `Vec`. Items Godot has no room for are left out |
| A `Callable` | `Option<godot.RefCounted>`, an object with a signal `called`. Emitting that calls it. Keep the object with `me.as_object().set_meta(...)` if you need it later |
| A `void*` that is only passed on, as in OpenXR | `u64` |

```blood
pub fn Board.draw(mut s: Board, me: godot.Control) needs { godot.Godot } {
    s.drawn += 1
    me.as_canvas_item().draw_rect(godot.Rect2 { position: godot.Vector2.zero(), size: me.get_size() }, godot.Color { r: 1.0, g: 0.0, b: 0.0, a: 1.0 })
}
```

### Callbacks on other threads

Godot mixes sound, loads files and writes its log on threads of its own. There are two kinds of callbacks for that.

**Loading, saving, importing and translating.** They run on any thread, several at once, and can use the engine:

```blood
pub fn Loader.load(l: Loader, me: godot.ResourceFormatLoader, path: str, original: str, threads: bool, cache: i64) -> godot.Variant needs { godot.Godot } {
```

They get the state to read, not to change, so there is no `mut`. This is so for every callback of
`ResourceFormatLoader`, `ResourceFormatSaver`, `ImageFormatLoaderExtension`, `EditorImportPlugin`,
`EditorSceneFormatImporter`, `EditorResourcePreviewGenerator` and `Translation`.

- As in GDScript, not all of the engine works on every thread. Files, images and new resources do. Nodes in the scene
  tree don't.
- A Blood object belongs to the thread that makes it, until the main thread uses it. So a loader can make one, set its
  properties and call its methods. After that only the main thread can, and a call from another thread is refused
  with an error.
- A preview may need a Blood resource that is open in the editor, and so belongs to the main thread. Load a copy with
  `CACHE_MODE_IGNORE` in `generate_from_path`.

**Sound and logging.** They get no node and no `godot.Godot`, but can change the state:

```blood
pub fn Playback.mix(mut p: Playback, scale: f64, frames: i64) -> Vec<godot.AudioFrame> {
```

This is so for every callback of `AudioStreamPlayback`, `AudioStreamPlaybackResampled`, `AudioEffectInstance` and
`Logger`.

- A lock keeps two threads from using one object at the same time. Scripts can read and set its properties at any
  time from the main thread. Those can only be numbers, `bool` and value types.
- Objects Godot passes to them are left out.
- If one fails, the error is logged and Godot gets zero or nothing as the result. For `mix` that ends the sound.
- Keep them short. The sound stops if `mix` takes longer than what it plays.
- Before the game quits, stop the sound and wait 0.2 seconds, so that Godot's sound thread lets go of it. When the window is closed,
  Godot quits at once, so turn that off with `set_auto_accept_quit(false)` and quit yourself.
  [`dusk.blood`](../examples/starlings/src/dusk.blood) in the bird game does this.
- A stream with a rate of its own needs `begin_resample()`. Call it in `instantiate_playback`, where the engine is.

`probes/nodes/src/anywhere.blood` has a synthesizer, an effect, a logger, a translation and file formats.

### Jobs

Work that takes longer than a frame can run on another thread. List it under `jobs` in `nodes.json`, like a
method:

```json
"jobs": [{ "name": "scale", "arguments": [{ "name": "points", "type": "PackedVector2Array" }, { "name": "by", "type": "float" }], "returns": "PackedVector2Array" }]
```

Then write two functions. The first does the work, the second gets the result:

```blood
pub fn Worker.scale(points: Vec<godot.Vector2>, by: f64) -> Vec<godot.Vector2> {
    let out: Vec<godot.Vector2> = []
    for p in points { out.push(godot.Vector2 { x: p.x * by.to_f32(), y: p.y * by.to_f32() }) }
    out
}
pub fn Worker.scale_done(mut s: Worker, me: godot.Node, points: Vec<godot.Vector2>) needs { godot.Godot } { answer(mut s, me, "scale", godot.Variant.PackedVector2Array { value: points.clone() }) }
```

Start it with `Worker.start_scale(me, points, 2.0)`, or from a script with `worker.start_scale(points, 2.0)`.
Tendon writes that function.

- The first function has no node and no `godot.Godot`, because the engine belongs to the main thread. Using it
  there doesn't compile.
- A job works on copies of its arguments. It can take and return numbers, text, value types such as `Vector2`,
  packed arrays, and arrays and dictionaries that say they hold numbers, text or value types.
- Results come in the order the jobs end, in a later frame or at the end of this one.
- If the node is freed, its result is dropped. If a job fails, the error is logged and there is no result.
- To hear about that, add `"failed": true` to the job in `nodes.json`, and write a third function. See below.
- Jobs share Godot's worker threads. About a third of them take jobs, which the project setting
  `threading/worker_pool/low_priority_thread_ratio` changes. The other jobs wait.
- When the game quits, running jobs are finished first and waiting ones are dropped. A job can't be stopped, so
  split up one that takes seconds.

A job can have up to 8 results. List them under `results` instead of `returns`:

```json
"results": [{ "name": "birds", "type": "PackedVector4Array" }, { "name": "following", "type": "int" }, { "name": "middle", "type": "Vector2" }]
```

The job ends with all of them in brackets, and the second function gets each as an argument, in the same order. From
`examples/starlings`:

```blood
    (out, following, if following > 0 { middle.over(following.to_f32()) } else { guide })
```

```blood
pub fn Flock.steer_done(mut f: Flock, me: godot.Node2D, birds: Vec<godot.Vector4>, following: i64, middle: godot.Vector2) needs { godot.Godot } {
```

Blood checks the types, but not the names. If two results have the same type, mind the order.

If a node waits for a job, it has to know when no result will come. In `examples/starlings`, the job `steer` has
`"failed": true`, so this is called:

```blood
pub fn Flock.steer_failed(mut f: Flock, me: godot.Node2D) { f.waiting = false; f.stale = false }
```

- It's called if `steer` fails, and also if `steer_done` does. What `steer_done` changed in the struct is undone by then.
  What it changed in Godot stays, as after [any callback that fails](#text-lists-and-objects-as-properties).
- It can start the next job. If it fails itself, the error is logged and that's all.
- It isn't called if the node is gone, if the game quits, or if the job never started, for example on another thread.

### Extending your own class

A class can extend another one of yours. List the parent first, and name it where a class of Godot's would be:

```json
{ "name": "TendonCreature", "parent": "Node2D", "state": "nodes.Creature", "callbacks": ["ready", "process", "exit_tree"] },
{ "name": "TendonBoss", "parent": "TendonCreature", "state": "nodes.Boss", "callbacks": ["ready"] }
```

The child's struct has a field `base`, which holds the parent's state. Its `new()` can change what that starts with:

```blood
pub struct Boss {
    angry: bool = false
    base: Creature
    rage: f64 = 0.5
    roars: i32 = 0
}
pub fn Boss.new() -> Boss { Boss { base: Creature { health: 100, awake: true, ..Creature.new() } } }
pub fn Boss.ready(mut b: Boss, me: godot.Node2D) needs { godot.Godot } {
    Creature.ready(mut b.base, me)
```

- The child has every property, method, signal, job and callback of its parent.
- A callback or method the child lists too replaces the parent's. A method needs the same types. To run both, call
  the parent's function yourself, as `Boss.ready` does.
- Scripts and Godot always get the version of the node's own class. Blood code that calls `Creature.power(...)` gets
  that function, whatever the node is.
- Other members can't be replaced. Two with the same name are an error when you build.
- Text, lists and objects are read with the parent's functions, such as `Creature.title(me)`.
- `"tool": true` isn't inherited, like `@tool` in GDScript.

### In the editor

A class normally sleeps in the editor, which only shows its properties. With `"tool": true` in `nodes.json` it runs
there too, like a GDScript with `@tool`:

```json
{ "name": "TendonMarker", "parent": "Node2D", "state": "nodes.Marker", "tool": true, "callbacks": ["ready", "process", "draw"] }
```

`godot.Engine.singleton().is_editor_hint()` says where the code is running. Take care with a tool: it can change
the scene that is open, and what it changes is saved with it. After a build, start the editor again.

### Editor plugins

A class that extends `EditorPlugin` is a plugin. It needs no `plugin.cfg` and no entry in the project settings: it is
there when the editor loads the extension. It makes the other parts itself:

```blood
pub fn Plugin.enter_tree(mut p: Plugin, me: godot.EditorPlugin) needs { godot.Godot } {
    note("plugin enter_tree")
    p.inspector = godot.EditorInspectorPlugin.cast(made("TendonInspector"))
    p.importer = godot.EditorImportPlugin.cast(made("TendonImporter"))
    p.exporter = godot.EditorExportPlugin.cast(made("TendonExporter"))
```

Classes that extend one that only the editor has always run there, and aren't part of an exported game. An importer
that returns `true` from `can_import_threaded` imports several files at once. Building again needs the editor to start
again.

`probes/plugin` is a complete one: it imports a file, draws a preview, adds to the inspector and changes an exported game.

### Vectors

`godot.Vector2` and `godot.Vector3` have the usual math. It runs in Blood without asking Godot, and gives the
same results. Blood has no operators for your own types, so they are functions:

```blood
b.push = from.direction_to(me.as_node_2d().get_position()).times(PUSH)
```

There are `new`, `zero`, `plus`, `minus`, `times`, `over`, `dot`, `cross`, `length`, `length_squared`, `normalized`,
`distance_to`, `direction_to`, `lerp`, `limit_length` and `move_toward`, and for `Vector2` also `angle`,
`from_angle` and `rotated`.

### Many nodes

Giving each node its own `_process` is fine. With 10,000 nodes, moving them all from one place took as long on
Windows and 18% less on Linux, because most of the time goes to Godot moving the node. What does help is
calling Godot less: arithmetic alone takes 5 to 8 ns per node, and a node that moves takes 50 to 150 ns.
[The benchmarks](benchmarks/README.md) have the details.

### Things to know

- `new()` runs when Godot makes the node, before it is in a scene. It can't use the engine; do that in
  `ready`. Then Godot sets the properties the scene changed. The editor also calls it once, to read the
  default values.
- There is no function for when a node is freed. Use `exit_tree` to clean up. It also runs when the node
  only leaves the tree, for example to move elsewhere.
- An object argument is an `Option`: a script can pass `null`, or an object that is already freed.
- If a callback fails, for example by reading past the end of a list, it stops, Godot logs why, and the
  node is as it was before the callback. In the editor, the script function that made the call stops too. In
  an exported game it goes on, and the call gives `null` or an empty value.
- While a node is running, nobody can call it or read its struct, itself included. Use `call_deferred` for that.
- Arrays and dictionaries are copies. Change one, then set it back, as with
  `let p = line.get_points()` and `line.set_points(p)`.
- The axes of a `Basis` are `b.axis_x()`, `axis_y()` and `axis_z()`, and `Basis.from_axes(x, y, z)` makes one.
  Its fields are rows, because that is how Godot stores it.
- Keep a `RefCounted` object longer than one callback with `keep()`, and give it back with `release()`.

[Decision 4](decisions/0004-nodes.md) explains why. [SUPPORTED.md](../sdk/generated/SUPPORTED.md) lists every
method that is left out.

## Export

```sh
python tools/setup_godot.py --templates                      # once, a 1.3 GB download
python tools/tendon.py export examples/sparks --to build/sparks
```

The folder holds the game, its data and the library. They have to stay together.

Windows can also make the game for Linux:

```sh
python tools/setup_godot.py --for linux                      # once: the Linux template and 7 MB of system libraries
python tools/tendon.py export examples/sparks --to build/sparks-linux --for linux
```

Windows can't mark a file as a program, so on Linux run `chmod +x sparks` once.

And Linux can make the game for Windows:

```sh
python tools/setup_godot.py --for windows                    # once: the Windows template
python tools/tendon.py export examples/sparks --to build/sparks-windows --for windows
```

If linking fails with `undefined symbol` and the name of a Windows function, add the name to the list for its library in
[`tools/windows`](../tools/windows).

## Godot 4.7

The commands build for Godot 4.8. With `--godot 4.7` they build for 4.7:

```sh
python tools/setup_godot.py --godot 4.7                      # once; add --templates to export
python tools/tendon.py build examples/hello --godot 4.7
```

The first build makes the bindings for 4.7 from that Godot's own API files, in `build/godot-4.7`. 386 methods are new in
4.8, so a game that uses one doesn't build for 4.7, and the compiler names the method.

A project holds the library of the last build. To go back to 4.8, build again without `--godot`.

## Supported targets

Godot 4.8 or 4.7 with single precision, on x86-64 Windows 11 or Ubuntu 24.04, with a CPU that has AVX2. The
descriptor and the extension itself refuse anything else, and say what they expected.
