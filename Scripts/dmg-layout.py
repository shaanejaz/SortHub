#!/usr/bin/env python3
"""Arranges a disk image's window by writing its .DS_Store, the file Finder
keeps window layouts in. Asking Finder itself would need permission to
control it.

Usage: dmg-layout.py <mounted volume> <width> <height> <icon size> <name=x,y>...
"""
import ctypes
import plistlib
import struct
import sys


def alias(path):
    """The old-style alias Finder uses to find a window's background."""
    services = ctypes.CDLL("/System/Library/Frameworks/CoreServices.framework/CoreServices")
    services.GetAliasSize.restype = ctypes.c_long
    services.GetAliasSize.argtypes = [ctypes.c_void_p]
    services.FSNewAlias.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
    reference, handle = ctypes.create_string_buffer(80), ctypes.c_void_p()
    if services.FSPathMakeRef(path.encode(), reference, None) or services.FSNewAlias(None, reference, ctypes.byref(handle)) or not handle.value:
        sys.exit(f"Couldn't make an alias to {path}")
    size = services.GetAliasSize(handle)
    return ctypes.string_at(ctypes.cast(handle, ctypes.POINTER(ctypes.c_void_p))[0], size)


def record(name, key, kind, value):
    text = name.encode("utf-16-be")
    body = {"blob": lambda: struct.pack(">I", len(value)) + value, "long": lambda: struct.pack(">I", value), "type": lambda: value}[kind]()
    return (name.lower(), key), struct.pack(">I", len(text) // 2) + text + key.encode() + kind.encode() + body


def store(records):
    """A B-tree of one page, inside the "buddy" layout that Finder expects."""
    records = [data for _, data in sorted(records)]
    page = struct.pack(">II", 0, len(records)) + b"".join(records)
    assert len(page) <= 0x1000, "too much for one page"
    tree = struct.pack(">IIIII", 2, 0, len(records), 1, 0x1000)
    # Blocks: this index itself, the tree's header, and the page.
    blocks = [0x800 | 11, 0x20 | 5, 0x1000 | 12]
    index = struct.pack(">II", len(blocks), 0) + struct.pack(">256I", *blocks, *[0] * (256 - len(blocks)))
    index += struct.pack(">I", 1) + b"\x04DSDB" + struct.pack(">I", 1)
    # Free space, by size: everything from 0x40 that isn't one of the blocks.
    for power in range(32):
        free = [1 << power] if 6 <= power <= 10 or 13 <= power <= 30 else []
        index += struct.pack(">I", len(free)) + b"".join(struct.pack(">I", at) for at in free)
    data = bytearray(0x2000)
    header = b"Bud1" + struct.pack(">III", 0x800, 0x800, 0x800) + bytes.fromhex("0000100c000000870000200b00000000")
    for at, part in ((0, header), (0x20, tree), (0x800, index), (0x1000, page)):
        data[at:at + len(part)] = part
    return struct.pack(">I", 1) + bytes(data)


volume, width, height, icon = sys.argv[1], *map(int, sys.argv[2:5])
window = {
    "WindowBounds": f"{{{{200, 120}}, {{{width}, {height + 28}}}}}",  # with the title bar
    "ShowSidebar": False, "ContainerShowSidebar": False, "ShowToolbar": False, "ShowStatusBar": False,
    "ShowPathbar": False, "ShowTabView": False, "SidebarWidth": 0,
}
icons = {
    "viewOptionsVersion": 1, "arrangeBy": "none", "iconSize": float(icon), "textSize": 13.0, "gridSpacing": 100.0,
    "gridOffsetX": 0.0, "gridOffsetY": 0.0, "labelOnBottom": True, "showIconPreview": False, "showItemInfo": False,
    "scrollPositionX": 0.0, "scrollPositionY": 0.0,
    "backgroundType": 2, "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
    "backgroundImageAlias": alias(volume + "/.background/background.tiff"),
}
records = [
    record(".", "bwsp", "blob", plistlib.dumps(window, fmt=plistlib.FMT_BINARY)),
    record(".", "icvp", "blob", plistlib.dumps(icons, fmt=plistlib.FMT_BINARY)),
    record(".", "icvl", "type", b"icnv"),
    record(".", "vSrn", "long", 1),
]
for place in sys.argv[5:]:
    name, position = place.rsplit("=", 1)
    x, y = map(int, position.split(","))
    records.append(record(name, "Iloc", "blob", struct.pack(">IIII", x, y, 0xFFFFFFFF, 0xFFFF0000)))
with open(volume + "/.DS_Store", "wb") as file:
    file.write(store(records))
