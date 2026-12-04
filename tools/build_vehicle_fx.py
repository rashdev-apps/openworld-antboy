"""Create the original soft alpha mask shared by the vehicle particles."""

import math
import struct
import zlib
from pathlib import Path

SIZE = 48
OUTPUT = Path(__file__).resolve().parents[1] / "assets" / "textures" / "vehicle_particle.png"


def png_chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def main():
    pixels = bytearray()
    for y in range(SIZE):
        pixels.append(0)
        for x in range(SIZE):
            dx = (x + 0.5) / SIZE * 2 - 1
            dy = (y + 0.5) / SIZE * 2 - 1
            radius = math.hypot(dx, dy)
            edge = max(0.0, 1.0 - radius ** 2)
            cloud = 0.93 + 0.07 * math.sin(dx * 14 + dy * 5) * math.cos(dy * 12 - dx * 4)
            pixels.extend((255, 255, 255, round(255 * edge ** 1.85 * cloud)))
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    header = struct.pack(">2I5B", SIZE, SIZE, 8, 6, 0, 0, 0)
    OUTPUT.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", header)
        + png_chunk(b"IDAT", zlib.compress(pixels, 9))
        + png_chunk(b"IEND", b"")
    )


if __name__ == "__main__":
    main()
