# Nodes written in Blood

How a game written in Blood talks to Godot, and why it works this way. `probes/nodes` uses all of it.

## A class is a struct, some functions and an entry in a list

A node class is a `Copy` struct with a `new()`, plus functions that take the state and the node. A `nodes.json` lists what Godot should see: callbacks, properties, methods and signals. `tendon nodes` turns that list into the functions Godot calls. They call the game's functions with exact types, so a wrong name or argument is a compile error.

A list was chosen because Blood's traits can't use the engine (they are strictly pure), and a derive macro that did the same would be much more code. One could be added later on top of the same callbacks.

## Handles are ids

A `godot.Node2D` is the object's instance id, never an address. Every call looks the object up. Using a freed object logs `Method called on a freed object` and ends the callback, and nothing is read from freed memory.

Game code gets the engine through `needs { godot.Godot }`, which only a running callback provides. It has no way to `std.Unsafe`.

## A callback finishes or it didn't happen

The state is copied in when a callback starts and stored when it ends. After a trap the state is as it was before, and the trap is in Godot's log with the name of the method. What the callback already told the engine to do is not undone.

A node that is running can't be entered again, because the inner call's changes would be lost when the outer one ends. The error says to use `call_deferred`. This includes a signal that leads back to the node that emitted it.

Only the thread that loaded the extension may call Blood nodes.

## Reference counting

A `RefCounted` that a callback gets or makes is held until the outermost callback ends, also if it traps. `keep()` holds it longer, `release()` gives that back. Because a handle is an id, forgetting `keep()` gives the error above and not a crash.

## Shutting down

Godot tells an extension once to stop. If it ever did so twice, the memory behind the extension would be
gone, so eight bytes per start are kept on purpose to say so. Everything else is freed.

## Text

Text crosses as `str`. The strings Godot needs are made for one call and freed after it. If a call is refused after its text was made, for example because another argument is a freed object, those few bytes stay allocated.

## Not supported yet

- Methods that use arrays, dictionaries or packed arrays, about 1,150 of them. `sdk/generated/manifest.json` lists every method left out and why.
- Text and objects as properties, and objects as the result of a Blood method.
- Overriding virtual methods other than `_enter_tree`, `_ready`, `_process`, `_physics_process` and `_exit_tree`.
- Running in the editor. The editor shows placeholders with the right properties and defaults.
