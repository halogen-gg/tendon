# Changelog

[docs/support.md](docs/support.md) says what a version number promises and how to upgrade.

## 1.0.0

The first release. For Godot 4.8-stable and Blood 0.0.21, on x86-64 Windows 11 and Ubuntu 24.04.

- Nodes and resources in Blood, with properties, methods, signals and 37 of Godot's overridable methods
- Bindings for 1,069 classes and 15,740 methods, generated from Godot's own API files by a program written
  in Blood
- `tools/tendon.py` checks the setup, builds an extension and exports a game
- A failed callback is logged and undone, and a call on a freed object is an error. Neither ends the game
- Three small games: Sparks (2D), Lanterns (3D) and Switchboard (buttons, levels, a save file)
- Benchmarks against the same extension in C and in GDScript

[Known limits](docs/support.md#limits)
