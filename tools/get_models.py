"""Makes the model files that AMT Extended+ needs for smooth curves and edges, from your own copy of GTA San Andreas.

Double-click this file and follow the text in the window, or give it the folder of the game:

    python tools/get_models.py "C:/Games/GTA San Andreas"

A guide with every step: docs/get-models.md

The models belong to Rockstar Games, so they are not part of this repository. The script only reads the game. It writes
into the folder "smooth" and adds the files to meta.xml. Python 3.8 or newer, nothing else is needed.
"""
import math
import os
import struct
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "smooth")
VERSION = 0x1803FFFF

# model: (name, texture file)
SHADES = {3458: ("vgncarshade1", "vgncarshade1"), 8558: ("vgshseing28", "vgsehseing1"), 8838: ("vgehshade01_lvs", "vgehshade")}
# model, name, axis that goes along the track (0 = x, 1 = y, 2 = z: the object lies down)
EDGES = [(3276, "cxreffencesld", 0), (970, "fencesmallb", 0), (997, "lhouse_barrier3", 0), (983, "fenceshit3", 1),
    (974, "tall_fence", 0), (3437, "ballypllr01_lvs", 2), (3498, "wdpillar01_lvs", 2), (3499, "wdpillar02_lvs", 2),
    (3440, "arptpillar01_lvs", 2)]
CONE = 1238

STRUCT, STRING, EXTENSION, TEXTURE, MATERIAL, MATERIALS = 1, 2, 3, 6, 7, 8
GEOMETRY, CLUMP, TEXTURE_NATIVE, TEXTURES, GEOMETRIES = 0xF, 0x10, 0x15, 0x16, 0x1A
NIGHT_COLORS = 0x253F2F9


# ---------------------------------------------------------------------------- Reading the game

class Archive:
    """gta3.img"""

    def __init__(self, path):
        self.file = open(path, "rb")
        if self.file.read(4) != b"VER2":
            sys.exit(path + " is not an archive of GTA San Andreas.")
        self.places = {}
        for _ in range(struct.unpack("<I", self.file.read(4))[0]):
            offset, size, _, name = struct.unpack("<IHH24s", self.file.read(32))
            self.places[name.split(b"\0")[0].decode("latin1").lower()] = (offset * 2048, size * 2048)

    def read(self, name):
        if name not in self.places:
            sys.exit(name + " is missing in gta3.img. Is this an unchanged game?")
        offset, size = self.places[name]
        self.file.seek(offset)
        return self.file.read(size)

    def read_chunk(self, name):
        """Without the empty rest of the last sector"""
        data = self.read(name)
        return data[:12 + struct.unpack_from("<I", data, 4)[0]]


def chunks(data):
    """(type, content, everything) of the parts of a RenderWare file"""
    offset = 0
    while offset + 12 <= len(data):
        kind, size, _ = struct.unpack_from("<III", data, offset)
        yield kind, data[offset + 12:offset + 12 + size], data[offset:offset + 12 + size]
        offset += 12 + size


def find_collision(archive, model):
    for name in archive.places:
        if not name.endswith(".col"):
            continue
        data, offset = archive.read(name), 0
        while data[offset:offset + 3] == b"COL":
            size = struct.unpack_from("<I", data, offset + 4)[0]
            if data[offset + 8:offset + 30].split(b"\0")[0].decode("latin1").lower() == model[:21]:
                return data[offset:offset + 8 + size]
            offset += 8 + size
    sys.exit("The collision of " + model + " is missing.")


def read_geometry(dff):
    """The first geometry: vertices, texture coordinates, day colors, night colors, triangles (a, b, c, material), textures"""
    clump = next(chunks(dff))[1]
    geometries = next(c[1] for c in chunks(clump) if c[0] == GEOMETRIES)
    data = next(c[1] for c in chunks(geometries) if c[0] == GEOMETRY)
    parts = {kind: content for kind, content, _ in chunks(data)}
    s = parts[STRUCT]
    flags, layers, triangle_count, count, _ = struct.unpack_from("<HBxIII", s, 0)
    offset, day, night = 16, [], []
    if flags & 8:
        day = [struct.unpack_from("<4B", s, offset + 4 * i) for i in range(count)]
        offset += 4 * count
    uv = [struct.unpack_from("<2f", s, offset + 8 * i) for i in range(count)]
    offset += 8 * count * (layers or (2 if flags & 0x80 else 1))
    triangles = []
    for i in range(triangle_count):
        b, a, material, c = struct.unpack_from("<4H", s, offset + 8 * i)
        if len({a, b, c}) == 3:
            triangles.append((a, b, c, material))
    offset += 8 * triangle_count + 24
    vertices = [struct.unpack_from("<3f", s, offset + 12 * i) for i in range(count)]
    for kind, content, _ in chunks(parts.get(EXTENSION, b"")):
        if kind == NIGHT_COLORS and len(content) > 4:
            night = [struct.unpack_from("<4B", content, 4 + 4 * i) for i in range((len(content) - 4) // 4)]
    names = []
    for kind, content, _ in chunks(parts[MATERIALS]):
        if kind == MATERIAL:
            texture = next(c[1] for c in chunks(content) if c[0] == TEXTURE)
            names.append(next(c[1] for c in chunks(texture) if c[0] == STRING).split(b"\0")[0].lower())
    return vertices, uv, day, night, triangles, names


def read_textures(txd):
    """name: the whole chunk"""
    content = next(chunks(txd))[1]
    return {c[1][20:52].split(b"\0")[0].lower(): c[2] for c in chunks(content) if c[0] == TEXTURE_NATIVE}


# ---------------------------------------------------------------------------- Writing models

def chunk(kind, content):
    return struct.pack("<III", kind, len(content), VERSION) + content


def string(text):
    return chunk(STRING, text + b"\0" * (4 - len(text) % 4))


def material(texture):
    empty = chunk(EXTENSION, b"")
    head = chunk(STRUCT, struct.pack("<I4BIIfff", 0, 255, 255, 255, 255, 0, 1, 1, 1, 1))
    return chunk(MATERIAL, head + chunk(TEXTURE, chunk(STRUCT, struct.pack("<I", 0x1106)) + string(texture) + string(b"") + empty) + empty)


def texture_file(textures):
    return chunk(TEXTURES, chunk(STRUCT, struct.pack("<HH", len(textures), 2)) + b"".join(textures) + chunk(EXTENSION, b""))


def save(name, data):
    with open(os.path.join(OUT, name), "wb") as file:
        file.write(data)
    print("smooth/" + name)


def save_edge(model, frame, vertices, uv, day, night, triangles, names):
    """The object begins at x = 0, its middle is y = 0 and it stands on z = 0. frame: the clump of a simple model"""
    low = [min(v[k] for v in vertices) for k in range(3)]
    high = [max(v[k] for v in vertices) for k in range(3)]
    vertices = [(v[0] - low[0], v[1] - (low[1] + high[1]) / 2, v[2] - low[2]) for v in vertices]
    center = [(h - l) / 2 for l, h in zip(low, high)]
    s = struct.pack("<IIII", 0x1002E, len(triangles), len(vertices), 1)
    s += b"".join(struct.pack("<4B", *c) for c in day) + b"".join(struct.pack("<2f", *c) for c in uv)
    s += b"".join(struct.pack("<4H", b, a, m, c) for a, b, c, m in triangles)
    s += struct.pack("<4fII", center[0], 0, center[2], math.sqrt(sum(c * c for c in center)), 1, 0)
    s += b"".join(struct.pack("<3f", *v) for v in vertices)
    materials = chunk(STRUCT, struct.pack("<I", len(names)) + struct.pack("<i", -1) * len(names)) + b"".join(material(n) for n in names)
    colors = chunk(NIGHT_COLORS, struct.pack("<I", 1) + b"".join(struct.pack("<4B", *c) for c in night))
    geometry = chunk(GEOMETRY, chunk(STRUCT, s) + chunk(MATERIALS, materials) + chunk(EXTENSION, colors))
    geometries = chunk(GEOMETRIES, chunk(STRUCT, struct.pack("<I", 1)) + geometry)
    save("edge%d.dff" % model, chunk(CLUMP, frame[0][2] + frame[1][2] + geometries + frame[3][2] + chunk(EXTENSION, b"")))


def brighten(model, day, night):
    """The game draws many of these objects very dark. Two of them are turned gray, so that they can get every color"""
    brightest = max(max(c[:3]) for c in day)
    if model == 970:
        day = [(max(80, int(max(c[:3]) * 255 / brightest)),) * 3 + (255,) for c in day]
        return day, [tuple(int(x * .75) for x in c[:3]) + (255,) for c in day]
    if model == 3437:
        day = [(90 + int(165 * max(c[:3]) / brightest),) * 3 + (255,) for c in day]
        return day, day
    return ([tuple(max(110, x) for x in c[:3]) + (255,) for c in day],
        [tuple(max(75, x) for x in c[:3]) + (255,) for c in night or day])


def save_cone(frame):
    """A simple cone of its own. Alpha 254 = this part does not get the color"""
    vertices, uv, day, triangles = [], [], [], []

    def quad(corners, tinted, shade):
        i = len(vertices)
        vertices.extend(corners)
        uv.extend([(.5, .5)] * 4)
        day.extend([(int((255 if tinted else 235) * shade),) * 3 + (255 if tinted else 254,)] * 4)
        triangles.extend([(i, i + 1, i + 2, 0), (i, i + 2, i + 3, 0)])

    def point(radius, k, z):
        return radius * math.cos(2 * math.pi * k / 8), radius * math.sin(2 * math.pi * k / 8), z

    b = .27
    base = [(-b, -b), (b, -b), (b, b), (-b, b)]
    quad([(*p, .05) for p in base], True, .8)
    for k in range(4):
        p, q = base[k], base[(k + 1) % 4]
        quad([(*p, 0), (*q, 0), (*q, .05), (*p, .05)], True, .6 + .1 * (k % 2))
    rings = [(.19, .05, True), (.147, .28, False), (.108, .48, True), (.04, .83, None)]
    for (r0, z0, tinted), (r1, z1, _) in zip(rings, rings[1:]):
        for k in range(8):
            quad([point(r0, k, z0), point(r0, k + 1, z0), point(r1, k + 1, z1), point(r1, k, z1)], tinted,
                .78 + .22 * math.cos(2 * math.pi * k / 8 - 1))
    i = len(vertices)
    for k in range(8):
        vertices.append(point(.04, k, .83))
        uv.append((.5, .5))
        day.append((255, 255, 255, 255))
    triangles.extend((i, i + k, i + k + 1, 0) for k in range(1, 7))
    night = [tuple(int(x * .7) for x in c[:3]) + (c[3],) for c in day]
    save_edge(CONE, frame, vertices, uv, day, night, triangles, [b"amt_white"])


def whiten(texture, name):
    """A copy of a texture where every pixel is white, but as transparent as before"""
    t = bytearray(texture)
    t[32:64] = name.ljust(32, b"\0")
    t[64:96] = b"\0" * 32
    block = 8 if t[100:104] == b"DXT1" else 16
    size = struct.unpack_from("<I", t, 112)[0]
    for k in range(116, 116 + size, block):
        k += block - 8
        a, b = struct.unpack_from("<HH", t, k)
        struct.pack_into("<HH", t, k, *((0xFFFF, 0xFFDE) if a > b or block == 16 else (0xFFDE, 0xFFFF)))
    return bytes(t)


# ---------------------------------------------------------------------------- All files

def find_texture_file(game, name):
    """The texture file of an object, from the .ide files"""
    for folder, _, files in os.walk(os.path.join(game, "data")):
        for file in files:
            if file.lower().endswith(".ide"):
                with open(os.path.join(folder, file), errors="ignore") as lines:
                    for line in lines:
                        parts = [p.strip().lower() for p in line.split("#")[0].split(",")]
                        if len(parts) >= 5 and parts[0].isdigit() and parts[1] == name:
                            return parts[2]
    sys.exit(name + " is missing in the .ide files.")


def add_to_meta():
    path = os.path.join(ROOT, "meta.xml")
    with open(path, encoding="utf-8", newline="") as file:
        meta = file.read()
    newline = "\r\n" if "\r\n" in meta else "\n"
    names = ["shade.txd"] + ["%d.%s" % (m, kind) for m in SHADES for kind in ("dff", "col")]
    names += ["edge.txd"] + ["edge%d.dff" % e[0] for e in EDGES] + ["edge%d.dff" % CONE]
    lines = "".join('\t<file src="smooth/%s" />%s' % (n, newline) for n in names if 'src="smooth/%s"' % n not in meta)
    if lines:
        with open(path, "w", encoding="utf-8", newline="") as file:
            file.write(meta.replace("</meta>", lines + "</meta>"))
        print("meta.xml")


def is_game(folder):
    return os.path.isfile(os.path.join(folder, "models", "gta3.img"))


def find_game():
    """The folder that MTA uses, or None"""
    try:
        import winreg
        path = r"SOFTWARE\WOW6432Node\Multi Theft Auto: San Andreas All\Common"
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, path) as key:
            folder = winreg.QueryValueEx(key, "GTA:SA Path")[0]
        return folder if is_game(folder) else None
    except (ImportError, OSError):
        return None


def ask_for_game():
    found = find_game()
    if found:
        print("GTA San Andreas was found here:\n\n    %s\n" % found)
        print("Press Enter to use it, or type another folder and press Enter.")
    else:
        print("In which folder is GTA San Andreas? It is the folder with gta_sa.exe.")
        print("Type it, or pull the folder from the Explorer into this window. Then press Enter.")
    while True:
        folder = input("\n> ").strip().strip('"') or found or ""
        if is_game(folder):
            return folder
        print("There is no models\\gta3.img in this folder. Please try another one.")


def make_all(game):
    archive = Archive(os.path.join(game, "models", "gta3.img"))

    shade_textures = {}
    for model, (name, textures) in SHADES.items():
        dff = archive.read_chunk(name + ".dff")
        save("%d.dff" % model, dff)
        save("%d.col" % model, find_collision(archive, name))
        for texture, data in read_textures(archive.read_chunk(textures + ".txd")).items():
            if texture in read_geometry(dff)[5]:
                shade_textures.setdefault(texture, data)
    save("shade.txd", texture_file(list(shade_textures.values())))

    frame = list(chunks(next(chunks(archive.read_chunk(SHADES[3458][0] + ".dff")))[1]))
    needed = {}
    turns = [lambda v: v, lambda v: (v[1], -v[0], v[2]), lambda v: (v[2], -v[1], v[0])]
    for model, name, axis in EDGES:
        vertices, uv, day, night, triangles, names = read_geometry(archive.read_chunk(name + ".dff"))
        if model == 970:
            names = [b"amt_rail" if n == b"fencekb_64h" else b"amt_white" for n in names]
        for texture in names:
            if not texture.startswith(b"amt_"):
                needed[texture] = find_texture_file(game, name)
        day, night = brighten(model, day, night)
        save_edge(model, frame, [turns[axis](v) for v in vertices], uv, day, night, triangles, names)
    save_cone(frame)

    edge_textures = [read_textures(archive.read_chunk(file + ".txd"))[texture] for texture, file in needed.items()]
    fences = read_textures(archive.read_chunk("fences.txd"))
    edge_textures += [whiten(fences[b"fencekb_64h"], b"amt_rail"), whiten(fences[b"blackmetal"], b"amt_white")]
    save("edge.txd", texture_file(edge_textures))
    add_to_meta()


def main():
    if not os.path.isfile(os.path.join(ROOT, "meta.xml")) or not os.path.isdir(OUT):
        sys.exit("The other files of AMT Extended+ are missing. Unpack the whole ZIP file first, then start this file again.")
    if len(sys.argv) > 1:
        if not is_game(sys.argv[1]):
            sys.exit("There is no models/gta3.img in this folder: " + sys.argv[1])
        make_all(sys.argv[1])
    else:
        make_all(ask_for_game())
    print("\nDone. All models are in the folder \"smooth\".")


# After a double click the window would close before anybody can read the text
try:
    main()
except (SystemExit, OSError) as error:
    if len(sys.argv) > 1:
        raise
    print("\nThat did not work:\n%s" % error)
if len(sys.argv) == 1:
    input("\nPress Enter to close this window.")
