# Lists of nodes that a class keeps

Status: in 1.5.0. Date: 2026-12-25

## Why

A Blood class could remember one node, but not a list of them. So a game that moves many nodes asks Godot for the children in
every frame and casts each one. With 10,000 nodes that is [most of the gap to C](0003-performance.md#where-the-time-to-move-nodes-goes).

Ns per node with one call per frame, median of 5 runs:

| | Asks Godot | With a list | C by hand |
|---|---|---|---|
| Windows | 138 | 112 | 90 |
| Linux | 49 | 34 | 22 |

The first two columns ran in turns, with four times as many nodes in memory as in the benchmark that the last one is from.

With [the patch that keeps large blocks](0003-performance.md#large-blocks-stay-for-the-next-list-on-windows), measured
again on the same day: 123 to 96 on Windows and 47 to 31 on Linux, median of 6 runs.
C is still faster.

## What a game writes

In `nodes.json`:

```json
"lists": [{ "name": "birds", "type": "Node2D" }]
```

`build` writes `Flock.birds(me)` and `Flock.set_birds(me, list)` into `src/properties.blood`, as it does for text and lists in
properties:

```blood
pub fn Flock.fly(mut f: Flock, me: godot.Node2D, by: godot.Vector2) -> i64 needs { godot.Godot } {
    for bird in Flock.birds(me) {
        if bird.is_alive() { bird.translate(by); f.moved += 1 }
    }
    f.moved
}
```

- The type can be any class that extends `Node`. No cast is needed later, since only nodes of that type can get in.
- Godot and scripts don't see the list. It isn't in the inspector and isn't saved.
- It doesn't keep the nodes alive. One that was freed stays in the list as a handle that is not alive, like any other handle:
  `is_alive()` says so, and a call on it logs an error and ends the callback.
- `birds(me)` gives a copy. Changing it changes nothing until `set_birds`.
- A class has the lists of the Blood classes it extends, and any code can read them for another node of that class.
- If a callback fails, a change to the list stays, as with the properties that Godot keeps.

## How it works

- Each list has a record behind the state, after the text and lists in properties, and its ids in memory of their own.
  Godot has no way from a handle to that record without a method that scripts would see too. So the runtime has a table with
  chains, by the node's id. It grows with the number of lists. It has the lock that the table of nodes has, since threads can make nodes.
- Generated code in a game has no `std.Unsafe` and can't make a `Node2D` from a number. So each class of nodes in `godot` has
  the two functions `kept_list` and `keep_list`. The first list that is stored decides the class, and a call with another one
  is refused with an error.
- Classes without lists pay nothing for them, except for one more number that is checked when a node is freed.

## What we decided against

- A `Vec` in the state. The state is copied in for every callback and back after it, which is what undoes a failed one. That
  would copy the list every time, also in callbacks that don't use it, and lose its memory after a trap.
- The list as a property of the type `Array`. That works today, but copies one item at a time and needs a cast for each.
- A list that scripts can change. They could put in any node or number, so every read would have to check each item, and
  that check is what costs the time.

## Later, if someone needs it

Lists of `Resource`, which would have to hold what is in them, and private lists of numbers or vectors, for which a packed
array as a property works today.
