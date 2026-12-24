# Loading a new build without restarting the editor

Tendon can't do this yet. This is what we found out about it on 24 December 2026, with Godot 4.8.

## What Godot offers

An extension can be marked as reloadable. When its library changes, the editor stores the saved properties of
every object of its classes, stops the extension, loads the new library, ties the objects to it and sets the
properties again. For that, a class needs a function that makes its state for an object that already exists.

This is for the editor only. A running game never reloads an extension, also when it was started from the
editor. So the gain would be one restart less after each build, not changing a game while it plays.

## What is in the way

Blood leaves a function behind that runs when a thread ends, so a Blood library has to stay loaded
([decision 2](0002-gdextension.md#blood-cant-be-unloaded-on-windows)). Godot loads the new build from the same path as the old one:

| Same path, old library still loaded | Windows | Linux |
|---|---|---|
| Replace the file, as Godot does | refused, it is in use | works |
| Rename the old file first | works | not needed |
| Load it | the old library again | the old library again |
| Load it under a new name | the new library | the new library |

These were tried with the library of the hello example, outside of Godot.

## How it could work

`tools/tendon.py build` gives each build a new file name and writes it into `tendon.gdextension`, which Godot reads
again on a reload. Old libraries stay in memory until the editor closes. The runtime has to get a way to make
the state for an existing object, and to end its jobs first.

What a class remembers outside of its saved properties would start over, as it does when a scene is opened.

The other way is a patch for Blood that takes its function back when a library is unloaded. That touches how
every thread ends, for the same gain.
