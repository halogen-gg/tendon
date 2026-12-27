# Nodes written in Blood

How a game written in Blood talks to Godot, and why it works this way. `probes/nodes` uses all of it.

## A class is a struct, some functions and an entry in a list

A node class is a `Copy` struct with a `new()`, plus functions that take the state and the node. A `nodes.json` lists what Godot should see: callbacks, properties, methods and signals. `tendon nodes` turns that list into the functions Godot calls. They call the game's functions with exact types, so a wrong name or argument is a compile error.

A list was chosen because Blood's traits can't use the engine (they are strictly pure), and a derive macro that did the same would be much more code. One could be added later on top of the same callbacks.

Which callbacks a class can have depends on what it extends. `tendon generate` writes that from Godot's dump into `sdk/generated/callbacks.json`, so `draw` on a plain `Node` is refused with the class it needs.

## Handles are ids

A `godot.Node2D` is the object's instance id, never an address. Every call looks the object up. Using a freed object logs `Method called on a freed object` and ends the callback, and nothing is read from freed memory.

Game code gets the engine through `needs { godot.Godot }`, which only a running callback provides. It has no way to `std.Unsafe`.

## Making and freeing a node

`new()` gives the state first, then Godot makes the parent object, then the two are tied together. `new()` can't use the engine, because there is no node yet. If it traps, the log has the reason, the script gets `null` and nothing is left behind. A Blood class can extend any class Godot can make, or another Blood class.

The state is plain memory without anything to clean up, so it is dropped when Godot frees the node, and no Blood code runs then. Code that wants to clean up does so in `exit_tree`.

## A class that extends another one in Blood

The child's struct has its parent's state in a field `base`. In memory they are apart: each class in the chain has a block of its own, the highest one first. A callback of the child gets `base` filled in from the parent's block, and both are stored when it ends. After a trap neither is.

The parent's block is at the same place in every descendant, so its callbacks, methods, properties and jobs run on a child as they are. Nothing is generated twice. The obvious other way, reading a child's struct as its parent's, isn't safe: Blood sorts the fields of a struct by size, so `base` can be anywhere in it.

Godot makes a node of the class at the top, not of the parent, or it would make the parent's state twice. It also asks only the node's own class for callbacks, so a child lists the ones it inherits.

A child can replace a method, but Godot isn't told. A typed call in GDScript goes straight to the method of the variable's type, so with two of them the same call would run one or the other, depending on how the script is written. Godot only has the first one, and the generated code picks the version for the class of the node. A method nobody replaces has no such check.

## Text, lists and objects as properties

A state is plain memory, because that is all Blood can read from and write to an address. So a property that is text, a list or an object lives next to the state as a Godot value. Getting or setting one runs no Blood code of the game, which is why a running node can use its own.

This has two effects. A trap doesn't undo a change to such a property. And a script that gets an `Array` or `Dictionary` property shares it, as it would with a GDScript class, while Blood gets a copy.

## A script can pass anything

A script that calls a method by name isn't checked by Godot. The runtime converts what Godot itself would convert, and refuses the rest with Godot's usual error. That includes an object of the wrong class, since calling a `Node` method on something else would corrupt memory. `null` and freed objects arrive as nothing.

## A callback finishes or it didn't happen

The state is copied in when a callback starts and stored when it ends. After a trap the state is as it was before, and the trap is in Godot's log with the name of the method. What the callback already told the engine to do is not undone.

Calls on the node whose callback is running skip the lookup of the object by its id. The runtime forgets that node as soon as Godot frees it, so a node that frees itself still gets the error above on its next call. If a call by name traps after its node is gone, the script sees a call that gave nothing, not a failed one: Godot words that error with the object, which no longer exists, and an exported game crashed there.

A call by name gets its arguments as copies, and a trap skips the code that frees them. So the exported function frees them after a trap, before it reports the error, since a script can listen to errors and call Blood again. For the same reason a binding looks whether the object still exists before it makes a `String` or an `Array` for it. What is left: if an *argument* is a freed object, the texts and arrays before it in that call are not freed. Each such call also logs an error.

A node that is running can't be entered again, because the inner call's changes would be lost when the outer one ends. The error says to use `call_deferred`. This includes a signal that leads back to the node that emitted it.

A Blood object is for the main thread, which is the one that loaded the extension, or before that for [the thread that made it](#callbacks-on-other-threads). [Jobs](0006-jobs.md) run on other threads, without a node.

## Reference counting

A `RefCounted` that a callback gets or makes is held until the outermost callback ends, also if it traps. `keep()` holds it longer, `release()` gives that back. Because a handle is an id, forgetting `keep()` gives the error above and not a crash.

## Shutting down

Godot tells an extension once to stop. If it ever did so twice, the memory behind the extension would be
gone, so eight bytes per start are kept on purpose to say so. Everything else is freed.

## Text

Text crosses as `str`, and so do a `StringName` and a `NodePath`. Godot turns text into either where a script or a scene passes it. The strings Godot needs are made for one call and freed after it. If a call is refused after its text was made, for example because another argument is a freed object, those few bytes stay allocated.

## Arrays and dictionaries

They cross as copies: a packed array is a `Vec` of its items, an `Array` a `Vec<godot.Variant>`, a typed array a `Vec` of its type, and a `Dictionary` a list of entries in Godot's order. Nothing has to be freed, and changing a copy changes nothing in Godot until it is passed back. In Godot these are shared, so this differs from GDScript on purpose.

- Packed arrays cross in blocks of 64 items, and a list goes into a property without a second copy. An `Array` crosses one item at a time, so it costs far more per item.
- `Object.property_len`, `property_item` and `property_entry` read a part of a list in a property. They look it up each time and copy only what they return, so Blood never holds a list that a script could change or free. One item took about 0.8 µs on Windows, whatever the length, and copying an `Array` of 100,000 numbers 3.7 ms. Reading most of a list is faster with a copy.
- A null object in a typed array is a handle that is not alive.
- In nodes.json, `Array[int]` names what an array holds. Godot only checks that it gets an array, for a typed call too, so the runtime
  looks at the items before the game's code runs, by Godot's own rule for converting values. Godot's own setters do the same,
  but leave the property empty if an item doesn't fit. Ours keeps the old value.
- In a method, numbers and value types go straight between Godot's array and the `Vec`. 10,000 numbers in and out took 0.13 ms on
  Windows, 0.31 ms as a plain `Array` and 0.01 ms as a packed array. Other items cross one at a time, as in an `Array`, and for
  objects the class is checked too: 2.9 ms for 10,000 of the game's own.
- Such a property always holds an array with that type. One that has it already is shared, any other one copied.
- A script's function that wants an `Array[int]` refuses a plain array from a signal. So `emit_signal` gives lists their types on the way.
  Emitting in another way, such as `call_deferred("emit_signal", ...)`, doesn't.
- A job gets a copy of its own. Godot shares arrays, and a script could change one while the worker reads it.
- A scene only stores the nodes in an array if the property describes it as a script does, with `PROPERTY_HINT_TYPE_STRING`. With
  `PROPERTY_HINT_ARRAY_TYPE`, which Godot's own classes use, they were lost when the scene was saved or exported.
- `Dictionary[String, int]` works the same way. Blood gets a `std.OrderedMap`, because `Map` moves its last entry into the gap when one is
  removed, and Godot would then get another order back. For its keys, the value types of the bindings have `Eq` and `Hash`.
- Objects can't be keys. A freed one would become an empty key, and several of them the same one.
- 10,000 entries in and out took 2.3 ms with numbers as keys and values, and 3.1 ms as a plain `Dictionary`. With text as keys it was
  8.1 ms and 6.6 ms. That was on Windows, where `duplicate()` in Godot itself took 2 ms.
- A property can be a `Variant`. It uses the same slot as the others, and Godot gets the description that it has for a script's own, so the
  inspector offers every type. Arrays in it are shared with scripts, as in GDScript.
- An array or dictionary that contains itself has no copy. Reading one is refused, and so is nesting more than 100 deep.
- Like with text, a call refused halfway leaves its copy allocated.

## Callbacks on other threads

- Godot calls some methods on its own threads. The generator has the list. It isn't in Godot's API dump, so it comes from reading Godot's code and from watching the editor and a game. Every object of such a class has a `Mutex` of Godot's.
- For sound and logging, functions get no node and no `godot.Godot`, so using the engine there doesn't compile. The lock is held while one runs. None of them can wait for a thread that waits for the lock.
- For loading, saving, importing and translating, functions get the engine and a copy of the state, and can't change it. The lock is held only while the state is copied. So several can run at once, and a loader can load another file of its own kind, on the main thread too.
- Each thread that runs Blood has a `Context` of its own, with its frames and the objects it holds. `runtime/src/workers.blood` keeps those in a list and uses them again.
- An object remembers which thread made it. The main thread takes it over the first time it uses it. Until then `Header.serial` isn't 0, so the exported functions leave the call to `enter`, and calls on other objects cost no more than before.
- A lock of the system's guards the table of handles and that list, for a few instructions. It has memory of its own: threads that wait change it, while the one that has it writes the whole state of the runtime.
- After a trap the lock is given back by a second guarded call, as the trap skips everything else.
- Another thread may look up a handle while the table of handles grows, so the old table is kept until the extension stops. Together the old ones are smaller than the one in use.
- For sound and logging, an object in a `Variant` is only its id, and nothing keeps it alive.
- A sound that plays when the game quits is usually never freed by Godot, or only after the extension has stopped. Its own
  `AudioStreamGenerator` leaks the same way. A sound that stopped is freed by the main loop, after the sound thread has faded it out. So it
  doesn't help to wait while the extension stops: we tried, and Godot then freed the sound later and crashed in 47 of 144 runs. Stopping it
  0.03 seconds before quitting crashed 35 of 120 runs, 0.1 seconds none of 120. The bird game waits 0.2 seconds, and
  closed 144 times on Windows and 60 times on Linux without a crash or a leak. So if any object is left when the extension stops, everything it can reach stays in
  memory until the program ends. Only objects that the main thread alone uses are reported as never freed.

## Raw pointers

- What Godot reads through a pointer becomes part of the result, and what it passes becomes a list. `runtime/src/pointers.blood` copies both ways, and never writes more than Godot has room for.
- Some methods return memory that Godot reads later: packets and glyphs. It belongs to the object, and stays until the next result for the same purpose, or for glyphs until `_free_rid` for that text.
- Only the engine can hold a `Callable` that belongs to its own code. So Blood gets an object with a signal that is connected to it.
- `tools/every.py` writes a class for every method and calls them all. It works out the bytes of Godot's structures on its own, from the C layout rules.

## Not supported yet

- 16 methods that return a `Callable` or use a `Signal` or a raw pointer. `sdk/generated/manifest.json` lists every method left out and why.
- Using a Blood object on another thread after the main thread has.
- `Callable` and `Signal` in a Blood method or property. There is no way around yet.
