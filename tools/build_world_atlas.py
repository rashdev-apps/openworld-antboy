"""Pack the project's existing surface textures into one mobile-friendly tile atlas."""

from pathlib import Path

from PIL import Image, ImageOps, ImageStat

TEXTURES = Path(__file__).resolve().parents[1] / "assets" / "textures" / "pbr"
SOURCES = [
    "concrete_pavement_alb", "asphalt_02_alb", "rectangular_paving_alb", "brick_wall_001_gray",
    "grass_ground_alb", "forest_leaves_02_alb", "wood_floor_deck_alb", "painted_metal_shutter_gray",
]
TILE = 256
INTERIOR = 192
PADDING = (TILE - INTERIOR) // 2

atlas = Image.new("L", (TILE * 4, TILE * 2))
for index, name in enumerate(SOURCES):
    original = Image.open(TEXTURES / "processed" / f"{name}.jpg")
    gray = ImageOps.grayscale(original).resize((INTERIOR, INTERIOR), Image.Resampling.LANCZOS)
    mean = ImageStat.Stat(gray).mean[0]
    gain = (1.24, 1.58, 1.38, 1.25, 1.06, 1.02, 1.14, .70)[index]
    gray = gray.point(lambda value: min(255, max(90, round(185 + (value - mean) * gain))))
    wrapped = Image.new("L", (TILE, TILE))
    for row in (-1, 0, 1):
        for column in (-1, 0, 1):
            wrapped.paste(gray, (PADDING + column * INTERIOR, PADDING + row * INTERIOR))
    atlas.paste(wrapped, (index % 4 * TILE, index // 4 * TILE))

atlas.convert("RGB").save(TEXTURES / "district_material_atlas.jpg", quality=87, optimize=True)
