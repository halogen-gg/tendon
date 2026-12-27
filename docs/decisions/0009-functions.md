# Functions for classes that use each other

Status: in 1.7.0. Date: 2026-12-26

## Why

Writing the [bird game](../../examples/starlings) showed three things that were awkward. Reading a number of another Blood node took
`get` and a `match`, making a node took `instantiate`, a `match` and a cast, and a call took a list of `godot.Variant`. A
wrong name or type in any of these was only noticed when the game ran, or not at all.

`"functions": true` in nodes.json writes a function for each, with the types from nodes.json.
[Getting started](../getting-started.md#using-your-other-classes) shows them.

## Choices

- **Only if asked for.** `Flock.wind` could be the name of a function a game already has. Without the key, `build` writes the same as before.
- **`call_` in front of methods.** `Flock.fill` is the function that the game writes, and Blood has no two functions with one name.
- **A mistake ends the callback**, as with a freed node anywhere else in the SDK. The functions return plain values, so a game doesn't
  handle an error it can't do anything about. A game that isn't sure asks `is_class` first.
- **Everything goes through Godot, by name.** The other node's state belongs to that node's call: it is loaded at the start and stored
  at the end. Reading or changing it from outside while it runs would give an old value or lose the change. The call that Godot makes refuses
  a running node, reaches the version of a method the node's own class has, and works for classes on other threads.
- **The class is checked first.** Without that, another object that happens to have a method of that name would answer.
- **The node is the class of Godot's**, not a type of its own for each class. That is what `me`, `cast` and lists of nodes use.

## Classes as types

Status: in 1.8.0. Any type in nodes.json can be a class of the game's own.

- **Godot gets the class, Blood the one of Godot's that it extends**, for the reason above. So a game that changes a type from
  `Resource` to `Evening` changes no Blood code.
- **From Godot, nothing new checks it.** The runtime already refuses an object of the wrong class by the name in nodes.json.
- **From Blood, the generated code asks `is_class`** when an object goes into a property or a list, or is a method's result, because Blood
  can't tell a `Flock` from another `Node2D`. A mistake ends the callback. A freed object is let through, and is nothing to Godot.
- **Signals aren't checked**, except for [typed arrays and dictionaries](0004-nodes.md#arrays-and-dictionaries). Godot doesn't check their arguments either,
  whoever emits them.
- **Not for jobs**, which get no objects at all.

## What it costs

Ns for each, from another Blood node, in an exported game. Median of 21 runs of 20,000:

| | Windows | By hand | Linux | By hand |
|---|---:|---:|---:|---:|
| Read a number | 171 | 77 | 141 | 56 |
| Set a number | 190 | 73 | 161 | 54 |
| Call a method with one argument | 245 | 164 | 209 | 152 |
| Make a node and free it | 809 | 806 | 618 | 619 |

By hand means `get`, `set`, `call` and `instantiate`. Those don't check the class, and `set` doesn't tell the game when the node refuses.

It is meant for a few calls per frame. For thousands of nodes, let one node do the work, with
[a list](../getting-started.md#lists-of-nodes) or [a job](../getting-started.md#jobs).
