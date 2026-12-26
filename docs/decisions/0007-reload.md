# Loading a new build without restarting the editor

`python tools/tendon.py build FOLDER --reload` makes builds that an open editor loads when its window gets the focus
again. Built and tested in December 2026, with Godot 4.8 and 4.7.

## What Godot does

Before it unloads an extension, the editor stores the saved properties of every object of its classes. It takes
their state away, loads the new library, asks it for new state for each object, and sets the properties again.
Objects keep their identity, so scripts and scenes that hold one still do.

This is for the editor only. A running game never reloads an extension, also when it was started from the editor.

## Each build has its own name

Blood leaves a function behind that runs when a thread ends, so a Blood library has to stay loaded
([decision 2](0002-gdextension.md#blood-cant-be-unloaded-on-windows)). With the file name staying the same, a new
build is never seen:

| Same path, old library still loaded | Windows | Linux |
|---|---|---|
| Replace the file, as Godot does | refused, it is in use | works |
| Rename the old file first | works | not needed |
| Load it | the old library again | the old library again |
| Load it under a new name | the new library | the new library |

So with `--reload` the library is called something like `hello-r1798140914320.dll`, and `tendon.gdextension` says
which one it is. Godot reads that file again on every reload. The build deletes older ones, or leaves that to the
next build if one is in use. A build that changes nothing keeps the name, so nothing is loaded again.

Old libraries stay in the editor's memory until it closes. Everything Tendon keeps for a class or an object
is given back. On Windows, up to 4 MiB of [spare blocks](0003-performance.md#large-blocks-stay-for-the-next-list-on-windows)
can stay with each one, if classes that run in the editor use large lists.

The other way was a patch for Blood that takes its function back when a library is unloaded. That touches how
every thread ends, for the same gain.

## What starts over

Everything in the state that isn't a saved property, as when a scene is opened. `ready` doesn't run again. Jobs
that are waiting or running are dropped, and their `_done` isn't called. The reload waits for the ones that run.

## A crash in Godot

If the editor closes within a second or two after a reload, Godot can crash while it exits. It is writing its
class docs anew at that moment. We saw this without a window (`--headless`), with an extension in C as well as with
Tendon. With a window it closed normally in each of our four tries, and after three seconds in all eight
without one. Nothing is lost by then, but the gate waits before it closes the editor.

This looks like [godotengine/godot#111645](https://github.com/godotengine/godot/issues/111645), which
[#126531](https://github.com/godotengine/godot/pull/126531) fixes for Godot 4.9. We haven't tried that version.
