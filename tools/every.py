"""Writes a Blood class for each of Godot's classes that overrides everything it can, and the calls that try it.

    python tools/every.py CALLBACKS.JSON FOLDER

The classes come in parts, FOLDER/every0 and so on. One package with all of them takes minutes to build.

Each argument has to be the value made for its position, and each result the one made for position 0. Both sides
make those values on their own: this file has them in Blood and in GDScript.
"""

import json
import re
import struct
import sys
from pathlib import Path

KEYWORDS = set("namespace priv fn struct enum const test requires ensures view mut move let if else match loop for recur continue while return break "
               "region self Self true false assert fail try provide scope fork all race quote race_ok with_timeout _".split())
# Fields of a plain type in Blood. A letter stands for one number: f a fraction, i whole, u an id.
PLAIN = {
    "Vector2": (("x", "f"), ("y", "f")), "Vector2i": (("x", "i"), ("y", "i")),
    "Vector3": tuple((n, "f") for n in "xyz"), "Vector3i": tuple((n, "i") for n in "xyz"),
    "Vector4": tuple((n, "f") for n in "xyzw"), "Vector4i": tuple((n, "i") for n in "xyzw"),
    "Quaternion": tuple((n, "f") for n in "xyzw"), "Color": tuple((n, "f") for n in "rgba"),
    "Rect2": (("position", "Vector2"), ("size", "Vector2")), "Rect2i": (("position", "Vector2i"), ("size", "Vector2i")),
    "Transform2D": (("x", "Vector2"), ("y", "Vector2"), ("origin", "Vector2")),
    "Plane": (("normal", "Vector3"), ("d", "f")), "AABB": (("position", "Vector3"), ("size", "Vector3")),
    "Basis": (("row_x", "Vector3"), ("row_y", "Vector3"), ("row_z", "Vector3")),
    "Transform3D": (("basis", "Basis"), ("origin", "Vector3")),
    "Projection": tuple((n, "Vector4") for n in "xyzw"), "RID": (("id", "u"),),
}
PACKED = {"Byte": "u8", "Int32": "i32", "Int64": "i64", "Float32": "f32", "Float64": "f64", "String": "str",
          "Vector2": "godot.Vector2", "Vector3": "godot.Vector3", "Color": "godot.Color", "Vector4": "godot.Vector4"}
KINDS = "Nil bool int float String Vector2 Vector2i Rect2 Rect2i Vector3 Vector3i Transform2D Vector4 Vector4i Plane Quaternion AABB Basis Transform3D " \
        "Projection Color StringName NodePath RID Object Callable Signal Dictionary Array".split() + [f"Packed{n}Array" for n in PACKED]
PART = 100
NONE = -1
ANY = -2
# A pointer to these bytes, room for a number of them, the same but full of something else, room for a pointer to as
# many as the next argument says, and a result that is a pointer to 96. The shim gives each room's bytes back.
BYTES, ROOM, USED, LATER, GLYPHS = -3, -6, -9, -7, -8
# Added to the kind of the result to run the method on another thread.
APART = 1000
# Every method of these gets the state to change, and no object.
OWN = {"AudioEffectInstance", "AudioStreamPlayback", "AudioStreamPlaybackResampled", "Logger"}
# What the shim puts in place of the address and the id of the object, and of the name "every".
ADDRESS, ID, NAME = 0xADD, 0x1D, 0x5A
PADDING = chr(256)


def pack(form, *values):
    """The structure as text, a letter for each byte. Where nothing is, PADDING: anything can be there."""
    out, at = "", 0
    for count, kind in re.findall(r"(\d*)(\D)", form):
        count = int(count or 1)
        if kind == "x":
            out += PADDING * count
        else:
            out += struct.pack(f"<{count}{kind}", *values[at:at + count]).decode("latin-1")
            at += count
    return out


def pointers():
    """For each way to give something back through a pointer: the type and value in Blood, the kind of result and its
    value, and for each pointer the room it needs and the bytes that have to be there, as Godot's structures have them."""
    v2, v3 = lambda n: f"godot.Vector2 {{ x: {n}.5, y: {n + 1}.5 }}", lambda n: f"godot.Vector3 {{ x: {n}.5, y: {n + 1}.5, z: {n + 2}.5 }}"
    f2, f3 = lambda n: (n + .5, n + 1.5), lambda n: (n + .5, n + 1.5, n + 2.5)
    rid, me = lambda n: f"godot.RID {{ id: {n} }}", "me.instance_id()"
    frames = "[godot.AudioFrame { left: 1.5, right: -2.5 }, godot.AudioFrame { left: 3.0, right: 4.0 }]", pack("4f", 1.5, -2.5, 3, 4)
    glyph = lambda n: (f"godot.Glyph {{ start: {n}, end: {n + 1}, count: 3, repeat: 4, flags: 500, x_off: 0.5, y_off: 1.5, advance: 2.5, font_rid: {rid(7)}, font_size: 8, index: 9, span_index: -1 }}",
                       pack("iiBBHfffQiii4x", n, n + 1, 3, 4, 500, .5, 1.5, 2.5, 7, 8, 9, -1))
    shape = lambda s: (f"[godot.PhysicsServer{s}ExtensionShapeResult {{ rid: {rid(5)}, collider_id: {me}, shape: 6 }}, godot.PhysicsServer{s}ExtensionShapeResult {{ rid: {rid(7)}, collider_id: 0, shape: 8 }}]",
                       pack("QQQi4xQQQi4x", 5, ID, ADDRESS, 6, 7, 0, 0, 8))
    rest2 = f"godot.PhysicsServer2DExtensionShapeRestInfo {{ point: {v2(1)}, normal: {v2(3)}, rid: {rid(5)}, collider_id: {me}, shape: 6, linear_velocity: {v2(7)} }}", pack("4fQQi2f4x", *f2(1), *f2(3), 5, ID, 6, *f2(7))
    rest3 = f"godot.PhysicsServer3DExtensionShapeRestInfo {{ point: {v3(1)}, normal: {v3(4)}, rid: {rid(5)}, collider_id: {me}, shape: 6, linear_velocity: {v3(7)} }}", pack("6fQQi3f", *f3(1), *f3(4), 5, ID, 6, *f3(7))
    hit = lambda n: (f"godot.PhysicsServer3DExtensionMotionCollision {{ position: {v3(n)}, normal: {v3(n + 3)}, collider_velocity: {v3(n + 6)}, collider_angular_velocity: {v3(n + 9)}, depth: 0.5, local_shape: 2, collider_id: {me}, collider: {rid(3)}, collider_shape: 4 }}",
                     pack("12ffiQQi4x", *f3(n), *f3(n + 3), *f3(n + 6), *f3(n + 9), .5, 2, ID, 3, 4))
    contacts = lambda s, v, f: (f"Vec<(godot.Vector{s}, godot.Vector{s})>", f"[({v(1)}, {v(4)}), ({v(7)}, {v(9)})]", "bool", "true", [(ROOM, 512, pack(f"{4 * s}f", *f(1), *f(4), *f(7), *f(9))), None, (ROOM, 4, pack("i", 2))])
    info = "godot.ScriptLanguageExtensionProfilingInfo { signature: \"every\", call_count: 1, total_time: 2, self_time: 3 }"
    both, error = f"[{glyph(1)[0]}, {glyph(20)[0]}]", "godot.Error { value: 10 }"
    return {
        "frames": ("Vec<godot.AudioFrame>", frames[0], "", None, [(USED, 0, frames[1]), None]),
        "mix": ("Vec<godot.AudioFrame>", frames[0], "int", "2", [(USED, 0, frames[1]), None]),
        "packet": ("(godot.Error, Vec<u8>)", f"({error}, [1, 2, 3])", "int", "10", [(LATER, 8, "\1\2\3"), (ROOM, 4, pack("i", 3))]),
        # More than there is room for.
        "received": ("(godot.Error, Vec<u8>)", f"({error}, [7 for x in 0..40])", "int", "10", [(ROOM, 40, "\7" * 11), None, (ROOM, 4, pack("i", 11))]),
        "sent": ("(godot.Error, i64)", f"({error}, 5)", "int", "10", [(ROOM, 4, pack("i", 5))]),
        "glyphs": ("Vec<godot.Glyph>", both, GLYPHS, glyph(1)[1] + glyph(20)[1], []),
        "carets": ("godot.CaretInfo", "godot.CaretInfo { leading_caret: godot.Rect2 { position: " + v2(1) + ", size: " + v2(3) + " }, trailing_caret: godot.Rect2 { position: " + v2(5) + ", size: " + v2(7) + " }, leading_direction: 1, trailing_direction: 2 }",
                   "", None, [(ROOM, 40, pack("8fii", *f2(1), *f2(3), *f2(5), *f2(7), 1, 2))]),
        "profile": ("Vec<godot.ScriptLanguageExtensionProfilingInfo>", f"[{info}, {info}]", "int", "2", [(ROOM, 256, pack("4Q", NAME, 1, 2, 3) * 2), None]),
        "ray2": ("Option<godot.PhysicsServer2DExtensionRayResult>", f".Some(godot.PhysicsServer2DExtensionRayResult {{ position: {v2(1)}, normal: {v2(3)}, rid: {rid(5)}, collider_id: {me}, shape: 6 }})", "bool", "true",
                 [(ROOM, 48, pack("4fQQQi4x", *f2(1), *f2(3), 5, ID, ADDRESS, 6))]),
        "ray3": ("Option<godot.PhysicsServer3DExtensionRayResult>", f".Some(godot.PhysicsServer3DExtensionRayResult {{ position: {v3(1)}, normal: {v3(4)}, rid: {rid(5)}, collider_id: {me}, shape: 6, face_index: 7 }})", "bool", "true",
                 [(ROOM, 56, pack("6fQQQii", *f3(1), *f3(4), 5, ID, ADDRESS, 6, 7))]),
        "shapes2": ("Vec<godot.PhysicsServer2DExtensionShapeResult>", shape("2D")[0], "int", "2", [(ROOM, 512, shape("2D")[1]), None]),
        "shapes3": ("Vec<godot.PhysicsServer3DExtensionShapeResult>", shape("3D")[0], "int", "2", [(ROOM, 512, shape("3D")[1]), None]),
        "rest2": ("Option<godot.PhysicsServer2DExtensionShapeRestInfo>", f".Some({rest2[0]})", "bool", "true", [(ROOM, 48, rest2[1])]),
        "rest3": ("Option<godot.PhysicsServer3DExtensionShapeRestInfo>", f".Some({rest3[0]})", "bool", "true", [(ROOM, 56, rest3[1])]),
        "cast2": ("Option<(f64, f64)>", ".Some((0.25, 0.5))", "bool", "true", [(ROOM, 4, pack("f", .25)), (ROOM, 4, pack("f", .5))]),
        "cast3": ("Option<(f64, f64, Option<godot.PhysicsServer3DExtensionShapeRestInfo>)>", f".Some((0.25, 0.5, .Some({rest3[0]})))", "bool", "true", [(ROOM, 4, pack("f", .25)), (ROOM, 4, pack("f", .5)), (ROOM, 56, rest3[1])]),
        "contacts2": contacts(2, v2, f2),
        "contacts3": contacts(3, v3, f3),
        "motion2": ("(bool, godot.PhysicsServer2DExtensionMotionResult)", f"(true, godot.PhysicsServer2DExtensionMotionResult {{ travel: {v2(1)}, remainder: {v2(3)}, collision_point: {v2(5)}, collision_normal: {v2(7)}, collider_velocity: {v2(9)}, "
                    f"collision_depth: 0.5, collision_safe_fraction: 0.25, collision_unsafe_fraction: 0.75, collision_local_shape: 2, collider_id: {me}, collider: {rid(3)}, collider_shape: 4 }})", "bool", "true",
                    [(ROOM, 80, pack("10f3fiQQi4x", *f2(1), *f2(3), *f2(5), *f2(7), *f2(9), .5, .25, .75, 2, ID, 3, 4))]),
        "motion3": ("(bool, godot.PhysicsServer3DExtensionMotionResult)", f"(true, godot.PhysicsServer3DExtensionMotionResult {{ travel: {v3(1)}, remainder: {v3(4)}, collision_depth: 0.5, collision_safe_fraction: 0.25, collision_unsafe_fraction: 0.75, "
                    f"collisions: [{hit(1)[0]}, {hit(30)[0]}] }})", "bool", "true", [(ROOM, 2608, (pack("9f4x", *f3(1), *f3(4), .5, .25, .75) + hit(1)[1] + hit(30)[1]).ljust(2600, "\0") + pack("i4x", 2))]),
    }


def hexed(data):
    return f'"{data.hex()}".hex_decode()'


def expected(data):
    """What `pack` gave, and where its padding is, for the script."""
    return f'[{hexed(data.replace(PADDING, chr(0)).encode("latin-1"))}, {[i for i, c in enumerate(data) if c == PADDING]}]'


def packed(ty):
    return PACKED.get(ty[6:-5]) if ty.startswith("Packed") and ty.endswith("Array") else None


def numbers(ty, n):
    """The numbers in a plain value, in Blood's order."""
    count = [0]
    def walk(t):
        for field, kind in PLAIN[t]:
            if kind in PLAIN:
                yield field, kind, list(walk(kind))
            else:
                at = count[0]
                count[0] += 1
                yield field, kind, n + at * 0.25 if kind == "f" else n + at
    return list(walk(ty))


def blood_plain(ty, n):
    def text(t, fields):
        return f"godot.{t} {{ " + ", ".join(f"{f}: {text(k, v) if k in PLAIN else v}" for f, k, v in fields) + " }"
    return text(ty, numbers(ty, n))


def flat(fields):
    for _, _, v in fields:
        yield from flat(v) if isinstance(v, list) else [v]


def same_plain(ty, x, n):
    def walk(t, at, fields):
        for f, k, v in fields:
            yield from walk(k, f"{at}.{f}", v) if k in PLAIN else [f"{at}.{f} == {v}"]
    return " && ".join(walk(ty, x, numbers(ty, n)))


def script_plain(ty, n):
    v = list(flat(numbers(ty, n)))
    three = lambda i: f"Vector3({v[i]}, {v[i + 1]}, {v[i + 2]})"
    # Blood keeps the rows, a script makes a basis from its columns.
    basis = lambda: "Basis(" + ", ".join(f"Vector3({v[i]}, {v[i + 3]}, {v[i + 6]})" for i in range(3)) + ")"
    match ty:
        case "RID": return f"rid_from_int64({v[0]})"
        case "Transform2D": return f"Transform2D(Vector2({v[0]}, {v[1]}), Vector2({v[2]}, {v[3]}), Vector2({v[4]}, {v[5]}))"
        case "AABB": return f"AABB({three(0)}, {three(3)})"
        case "Basis": return basis()
        case "Transform3D": return f"Transform3D({basis()}, {three(9)})"
        case "Projection": return "Projection(" + ", ".join(f"Vector4({', '.join(map(str, v[i:i + 4]))})" for i in range(0, 16, 4)) + ")"
    return f"{ty}({', '.join(map(str, v))})"


class Maker:
    def __init__(self, known):
        self.classes = {c["name"] for c in known["classes"]}
        self.helpers = {}
        self.pointers = pointers()

    def blood(self, ty, n):
        """The value for `n` in Blood."""
        if ty in PLAIN:
            return blood_plain(ty, n)
        if ty.startswith("enum::"):
            return f"godot.{ty[6:]} {{ value: {n} }}"
        if ty.startswith("typedarray::"):
            item = ty[12:]
            return f"[{self.blood(item, n)}, {self.blood(item, n + 1)}]" if item not in self.classes else f"[{self.object(item)}]"
        if packed(ty):
            return "[" + ", ".join(self.item(packed(ty), k) for k in (n, n + 1)) + "]"
        match ty:
            case "bool": return "true"
            case "int": return str(n)
            case "float": return f"{n}.5"
            case "String" | "StringName" | "NodePath": return f'"tëxt {n}"'
            case "Variant": return f"godot.Variant.Int {{ value: {n} }}"
            case "Array": return f'[godot.Variant.Int {{ value: {n} }}, godot.Variant.Text {{ value: "x" }}]'
            case "Dictionary": return f"dictionary({n})"
        return f".Some({self.object(ty)})"

    def object(self, ty):
        return f"godot.{ty}.from_id(me.instance_id())"

    def item(self, ty, n):
        if ty.startswith("godot."):
            return blood_plain(ty[6:], n)
        return f'"tëxt {n}"' if ty == "str" else f"{n}.5" if ty.startswith("f") else str(n)

    def same(self, ty, x, n):
        """Whether `x` is the value for `n`, in Blood."""
        if ty in PLAIN:
            return same_plain(ty, x, n)
        if ty.startswith("enum::"):
            return f"{x}.value == {n}"
        if ty.startswith("typedarray::"):
            item = ty[12:]
            if item in self.classes:
                return f"{x}.len() == 1 && marked({x}[0].instance_id(), {n})"
            return f"{x}.len() == 2 && {self.same(item, f'{x}[0]', n)} && {self.same(item, f'{x}[1]', n + 1)}"
        if packed(ty):
            kind = packed(ty)
            one = lambda at, k: same_plain(kind[6:], at, k) if kind.startswith("godot.") else f"{at} == {self.item(kind, k)}"
            return f"{x}.len() == 2 && {one(f'{x}[0]', n)} && {one(f'{x}[1]', n + 1)}"
        match ty:
            case "bool": return x
            case "Variant": return f"is_int({x}, {n})"
            case "Array": return f"{x}.len() == 2 && is_int({x}[0], {n})"
            case "Dictionary": return f"is_dictionary({x}, {n})"
            case "int" | "float" | "String" | "StringName" | "NodePath": return f"{x} == {self.blood(ty, n)}"
        return f"marked({x}.instance_id(), {n})"

    def script(self, ty, n):
        """The value for `n` in GDScript."""
        if ty in PLAIN:
            return script_plain(ty, n)
        if ty.startswith("enum::"):
            return str(n)
        if ty.startswith("typedarray::"):
            item = ty[12:]
            return f"[{self.script(item, n)}]" if item in self.classes else f"[{self.script(item, n)}, {self.script(item, n + 1)}]"
        if packed(ty):
            kind = packed(ty)
            return f"{ty}([" + ", ".join(script_plain(kind[6:], k) if kind.startswith("godot.") else self.item(kind, k) for k in (n, n + 1)) + "])"
        match ty:
            case "bool": return "true"
            case "int" | "Variant": return str(n)
            case "float": return f"{n}.5"
            case "String": return f'"tëxt {n}"'
            case "StringName": return f'&"tëxt {n}"'
            case "NodePath": return f'^"tëxt {n}"'
            case "Array": return f'[{n}, "x"]'
            case "Dictionary": return f'{{"n": {n}}}'
        return f"marks[{n}]"

    def kind(self, ty):
        if ty == "":
            return NONE
        if ty == "Variant":
            return ANY
        if ty.startswith("enum::"):
            return KINDS.index("int")
        if ty.startswith("typedarray::"):
            return KINDS.index("Array")
        return KINDS.index(ty) if ty in KINDS else KINDS.index("Object")

    def blood_type(self, ty, required=False):
        if ty in PLAIN:
            return f"godot.{ty}"
        if ty.startswith("enum::"):
            return f"godot.{ty[6:]}"
        if ty.startswith("typedarray::"):
            item = ty[12:]
            return f"Vec<godot.{item}>" if item in self.classes else f"Vec<{self.blood_type(item)}>"
        if packed(ty):
            return f"Vec<{packed(ty)}>"
        simple = {"bool": "bool", "int": "i64", "float": "f64", "String": "str", "StringName": "str", "NodePath": "str", "Variant": "godot.Variant",
                  "Array": "Vec<godot.Variant>", "Dictionary": "godot.Dictionary"}
        return simple.get(ty) or (f"godot.{ty}" if required else f"Option<godot.{ty}>")


BLOOD = """/// Written by tools/every.py.
namespace every

priv fn is_int(v: godot.Variant, want: i64) -> bool { match v { .Int { value } => value == want, _ => false } }
priv fn dictionary(n: i64) -> godot.Dictionary {
    let d = godot.Dictionary.new()
    d.set("n", godot.Variant.Int { value: n })
    d
}
priv fn is_dictionary(d: godot.Dictionary, n: i64) -> bool { match d.get("n") { .Some(v) => is_int(v, n), .None => false } }
/// Whether this is the object the script made for `n`.
priv fn marked(id: u64, n: i64) -> bool needs { std.Unsafe, godot.Godot } { is_int(godot.Object.from_id(id).get_meta("n", godot.Variant.Nil), n) }
"""


def main():
    known = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    out = Path(sys.argv[2])
    make = Maker(known)
    by_class = {}
    for c in known["callbacks"]:
        by_class.setdefault(c["class"], []).append(c)
    # The biggest classes are split up too.
    chunks = [(name, list_[at:at + PART]) for name, list_ in by_class.items() for at in range(0, len(list_), PART)]
    parts, room = [], 0
    for name, list_ in chunks:
        if len(list_) > room:
            parts.append([[BLOOD], []])
            room = PART
        room -= len(list_)
        parts[-1].append((name, list_))
    calls = []
    for number, (blood, nodes, *mine) in enumerate(parts):
        write_part(make, number, blood, nodes, mine, calls)
        folder = out / f"every{number}"
        (folder / "src").mkdir(parents=True, exist_ok=True)
        package = (Path(__file__).resolve().parent.parent / "probes" / "every" / "package.blood").read_text(encoding="utf-8")
        (folder / "package.blood").write_text(package, encoding="utf-8", newline="\n")
        (folder / "nodes.json").write_text(json.dumps({"classes": nodes}, indent=1), encoding="utf-8")
        (folder / "src" / "every.blood").write_text("".join(blood), encoding="utf-8", newline="\n")
    write_calls(out, calls)
    print(f"{len(known['callbacks'])} methods of {len(by_class)} classes in {len(parts)} parts")


def write_part(make, number, blood, nodes, mine, calls):
    for name, list_ in mine:
        state = f"Every{number}{name}"
        nodes.append({"name": state, "parent": name, "state": f"every.{state}", "callbacks": [c["name"][1:] for c in list_]})
        blood.append(f"\n@derive(Copy)\npub struct {state} {{ calls: i64 = 0 }}\npub fn {state}.new() -> {state} {{ {state} {{ }} }}\n")
        for c in list_:
            own = c["name"][1:]
            function = own + "_" if own in ("copy", "clone") else f"r#{own}" if own in KEYWORDS else own
            takes, checks, gives, heard = "", "", {}, "null"
            for i, a in enumerate(c["arguments"]):
                n = 10 + a["at"]
                if a["type"].startswith("in::"):
                    word, at = a["type"].split("::")[1:]
                    at = [int(x) for x in at.split(",")]
                    if word == "address":
                        kind, same, gives[at[0]] = "u64", f"a{i} == {n}", (KINDS.index("int"), n)
                    elif word == "bytes":
                        kind, same = "Vec<u8>", f"a{i}.len() == 3 && a{i}[0] == 1 && a{i}[2] == 3"
                        gives[at[0]], gives[at[1]] = (BYTES, hexed(bytes([1, 2, 3]))), (KINDS.index("int"), 3)
                    elif word == "frames":
                        # As many as the argument with the number says.
                        count = 10 + at[1]
                        kind, same = "Vec<godot.AudioFrame>", f"a{i}.len() == {count} && a{i}[0].left == 0.5 && a{i}[{count - 1}].right == {count}.0"
                        gives[at[0]] = BYTES, hexed(b"".join(struct.pack("<ff", x + .5, x + 1) for x in range(count)))
                    else:
                        kind, same, gives[at[0]] = "Option<godot.RefCounted>", "true", (KINDS.index("Callable"), f'Callable(marks[{n}], "set_meta")')
                        heard = f"marks[{n}]"
                        checks += f'    if a{i} is .Some(c) {{ let _ = c.as_object().emit_signal("called", [godot.Variant.Text {{ value: "heard" }}, godot.Variant.Int {{ value: {n} }}]) }}\n'
                    takes += f", a{i}: {kind}"
                    checks += f"    assert {same}\n"
                    continue
                takes += f", a{i}: {make.blood_type(a['type'], a['required'])}"
                same = make.same(a["type"], f"a{i}", n)
                if a["type"] in make.classes and not a["required"]:
                    same = f"match a{i} {{ .Some(o) => marked(o.instance_id(), {n}), .None => false }}"
                checks += f"    assert {same}\n"
                gives[a["at"]] = make.kind(a["type"]), make.script(a["type"], n)
            given = c["returns"]
            result = f" -> {make.blood_type(given)}" if given and "out::" not in given else ""
            body = f"    {make.blood(given, 10)}\n" if result else ""
            rooms = []
            if given == "out::address":
                result, body, kind, want = " -> u64", "    10\n", KINDS.index("int"), "10"
            elif given.startswith("out::"):
                word, at = given.split("::")[1:]
                ty, value, kind, want, places = make.pointers[word]
                result, body = f" -> {ty}", f"    {value}\n"
                if word == "glyphs":
                    want = expected(want)
                else:
                    kind = make.kind(kind)
                for number_, place in zip(at.split(","), places):
                    if place:
                        # Room for as many frames as the next argument says.
                        size = 8 * (10 + int(at.split(",")[1])) if place[0] == USED else place[1]
                        gives[int(number_)] = place[0], size
                        rooms.append((int(number_), expected(place[2] if place[0] == LATER else place[2].ljust(size, "\0"))))
                want = want or "null"
            needs = "" if name in OWN else " needs { std.Unsafe, godot.Godot }" if "marked(" in checks or "emit_signal" in checks else " needs { std.Unsafe }" if ".from_id(" in body else ""
            first = f"mut s: {state}" if name in OWN else f"s: {state}, me: godot.{name}" if c["apart"] else f"mut s: {state}, me: godot.{name}"
            count = "    s.calls += 1\n" if "mut" in first else ""
            blood.append(f"pub fn {state}.{function}({first}{takes}){result}{needs} {{\n{checks}{count}{body}}}\n")
            if not given.startswith("out::"):
                # An object that comes back is the one the call was made on.
                returns = given.removeprefix("typedarray::")
                want = "null" if not given else make.script(given, 10) if returns not in make.classes else "[SELF]" if "::" in given else "SELF"
                kind = make.kind(given)
            # Whatever Godot passes that the game doesn't get.
            args = [gives.get(at, (KINDS.index("int"), 0)) for at in range(max(gives, default=-1) + 1)]
            args = ", ".join(f"{k}, {v}" for k, v in args)
            rooms = ", ".join(r for _, r in sorted(rooms))
            for where in (0, APART) if c["apart"] else (0,):
                calls.append(f'\t[&"{state}", &"{c["name"]}", {c["hash"]}, {kind + where}, "{name}", [{args}], {want}, [{rooms}], {heard}],\n')


def write_calls(out, calls):
    (out / "project").mkdir(parents=True, exist_ok=True)
    text = "extends Object\n## Written by tools/every.py. Class, method, hash, kind of result, name, arguments with their kinds, result,\n## what is in each room, and who hears from a Callable.\n\nconst SELF := &\"self\"\n\n\nstatic func all(marks: Dictionary) -> Array:\n\tvar calls := []\n"
    for at in range(0, len(calls), 100):
        text += f"\tcalls.append_array(part_{at // 100}(marks))\n"
    text += "\treturn calls\n"
    for at in range(0, len(calls), 100):
        text += f"\n\nstatic func part_{at // 100}(marks: Dictionary) -> Array:\n\treturn [\n" + "".join("\t" + c for c in calls[at:at + 100]) + "\t]\n"
    (out / "project" / "calls.gd").write_text(text, encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
