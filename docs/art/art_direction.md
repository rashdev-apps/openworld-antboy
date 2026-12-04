# Antboy — Art Direction & Asset Contract

This document is the source of truth for the current visual target and for the
Blender → glTF → Godot pipeline. It covers the **copper beetle** hero pass:
dark oxidised copper against graphite, amber optics, matte military surfaces,
and grounded PBR detail on a deliberately low-poly base.

The runtime target is **Mobile** on desktop previews and **gl_compatibility** on
Android. Every decision below keeps draw calls low and geometry within that
budget. The PBR pass adds texture instructions, not extra draw calls.

---

## 1. Visual pillars

1. **Readable silhouettes.** Every hero asset must read at a glance from the
   gameplay camera (3/4 rear, 6–10 m away): Antboy's antennae and copper
   carapace, the coupe's fastback and ducktail, the tank's track/turret stack,
   the gunship's rotor disc.
2. **Grounded materials.** Real vehicles are matte, dirty and slightly uneven.
   Military paint, aircraft skin and worn copper use high roughness, low
   specular and subtle grime. Only the car paint, glass and optics keep a
   controlled gloss.
3. **Stylised forms, realistic surface response.** Chamfered boxes and
   low-sided lofts, not high-frequency greeble. Realism comes from panel seams,
   rivets, weld lines, roughness variation and contact shadows rather than from
   dense geometry.
4. **Dusk-friendly.** Windows, visors, lamps and beacons emit; the scene must
   still read when the climate system rolls to night.

---

## 2. PBR surface library

The base GLB materials carry only the palette. Godot adds the PBR surfaces at
runtime through the `SurfaceMaterials` autoload
(`src/core/surface_materials.gd`), so the glTF exporter never needs to carry
procedural node graphs.

- `assets/textures/pbr/processed/` — 512 px runtime maps with VRAM compression.
- The raw CC0 Poly Haven sets live outside the shipped project (a local
  `pbr_source/` folder) so they are not packed into the APK.
- `panel_nor.jpg` / `panel_rough.jpg` — panel seams, rivets and access hatches.
- `grime_albedo.jpg` / `grime_rough.jpg` — broad dust, streak and stain
  variation.

**How the override works**

- `SurfaceMaterials` walks every `MeshInstance3D` and `MultiMeshInstance3D` in
  the world and inspection bay.
- It applies a triplanar `StandardMaterial3D` override to every supported
  surface: albedo, normal, roughness, `uv1_triplanar`, and a shared world-space
  scale.
- It skips emissive, transparent, glass and window materials; `Glass`, `Visor`
  and `Optics` get dedicated glass/lens treatment instead.
- Window materials receive a day/night emission update from the climate system.
- The same override works on the Android `gl_compatibility` renderer and in the
  desktop OpenGL3 previews. SSAO/SSR are not available on `gl_compatibility`, so
  panel lines and contact shadows are authored rather than screen-space.

**Hero surface mapping**

| Surface | Config | Notes |
| --- | --- | --- |
| `CarPaint` | `_panel_detail(0.45, 0.65, 0.34)` | Deep metallic red, clearcoat 0.35 |
| `MilitaryGreen` | `_weathered(0.55, 0.90, 1.0)` | Matte olive, no dielectric specular blowout |
| `AircraftGray` | `_weathered(0.55, 0.80, 0.80)` | Matte gunship skin |
| `Copper` / `ChitinEdge` | `_weathered(...)` | Worn copper and chitin |
| `ArmorDeep` / `AntShell` | `_weathered(...)` | Shadowed armour and carapace |
| `CeramicOlive` | `_weathered(...)` | Camouflage panels |
| `Ceramic` / `CeramicBlue` | `_panel_detail(...)` | Markings and light panels |

Texture import settings: VRAM compression (`compress/mode=2`), mipmaps on,
normal-map import for `panel_nor.jpg`, and `detect_3d/compress_to=0` so the
mobile importer does not re-compress the same maps per model.

**Ground surfaces**

| World material | Texture set |
| --- | --- |
| `Sidewalk` / plaza paving | `concrete_floor_worn_001` |
| `Sand` | `aerial_sand` |
| `Marsh` | `aerial_grass_rock` |

**Rules**

- Add a colour to `PALETTE`; never create a one-off material in a builder.
- Painted metal gets a controlled clearcoat; military and aircraft paint stay
  matte with clearcoat off and reduced `metallic_specular`.
- Emission is driven by `EMISSIVE`; do not add Blender shader graphs that glTF
  cannot carry.
- Keep one material per semantic surface. Materials are shared across assets so
  they batch, and `SurfaceMaterials` only needs one override per shared material.
- Do not bake large grime/panel textures into the GLB; the runtime override is
  the single source of truth.

---

## 3. Shared palette

All colours in `tools/build_models.py` (`PALETTE`) and the environment
extension in `tools/build_open_world.py`. Hex values are sRGB; `material()`
converts to linear before export.

### Hero assets

| Key | Hex | Metallic | Roughness | Use |
| --- | --- | ---: | ---: | --- |
| `Copper` | `5A2E1C` | 0.82 | 0.46 | Antboy carapace, trim, fountain beacon |
| `ChitinEdge` | `8A5A32` | 0.68 | 0.42 | Highlight edges, antennae, ID tiles |
| `ArmorDeep` | `3E1E18` | 0.58 | 0.52 | Shadowed armour, shoulder shells |
| `ArmorAmber` | `A33B2A` | 0.60 | 0.36 | Hazard trim, brake calipers, tow eyes |
| `Graphite` | `1B2228` | 0.35 | 0.58 | Undersuit, tracks, dark machinery |
| `Steel` | `20272D` | 0.78 | 0.50 | Structural metal, grille surround |
| `Titanium` | `5E5547` | 0.68 | 0.52 | Warm machined parts, wheel bolts |
| `Anodized` | `2A3138` | 0.72 | 0.48 | Rims, track pads, fasteners |
| `CarPaint` | `5A1210` | 0.75 | 0.34 | Scout Coupe; clearcoat 0.35 |
| `MilitaryGreen` | `2A3324` | 0.15 | 0.82 | Bastion Tank hull/turret |
| `AircraftGray` | `22303A` | 0.30 | 0.66 | Hornet Gunship |
| `Glass` | `16242E` | 0.45 | 0.14 | Canopies, optics housings |
| `Rubber` | `0B0D10` | 0.02 | 0.80 | Tyres, track belts |
| `Ceramic` | `A8A698` | 0.05 | 0.50 | Civilian shirts, light panels, markings |
| `CeramicOlive` | `4A5340` | 0.10 | 0.56 | Camouflage panels |
| `CeramicBlue` | `3F5660` | 0.20 | 0.46 | Rescue markings |
| `RallyWheel` | `4A4F54` | 0.82 | 0.46 | Spare/utility wheels |
| `TireEdge` | `1A1D20` | 0.02 | 0.88 | Tyre shoulders and tread blocks |
| `BlackSteel` | `171C21` | 0.55 | 0.45 | Housings, seams, trim |

### Emissive set

`EMISSIVE` in `build_models.py` maps a palette key to emission strength. These
are the only materials allowed to emit. `SurfaceMaterials` further dims lenses
in the inspection bay so headlights and optics read as lamps rather than white
blobs.

| Key | Hex | Strength | Use |
| --- | --- | ---: | --- |
| `Visor` | `B06A22` | 0.28 | Antboy visor and compound lenses |
| `Optics` | `A87A30` | 0.18 | Sensors, fountain beacon |
| `StopLamp` | `FF3B22` | 1.30 | Brake lights, taillight bar, rooftop beacons |
| `WarmLight` | `FFC46E` | 1.50 | Streetlamp lenses, tunnel strips |
| `Lamp` | `FFF3D6` | 0.90 | Headlights, running lights, searchlight |
| `WindowWarm` | `FFC46E` | 1.20 | Lit shopfronts / apartments |
| `WindowCool` | `9FD4E0` | 0.60 | Cold office glass |
| `NeonCyan` | `5FD3D8` | 1.90 | Signage accents |
| `NeonOrange` | `FF9A4A` | 1.90 | Signage accents |

### Environment extension

| Key | Hex | Use |
| --- | --- | --- |
| `Road` | `2E3640` | Asphalt |
| `Curb` | `C6BDAC` | Kerbs, drainage edges |
| `Sidewalk` / `Paver` | `B4A997` / `C0AE96` | Paving |
| `PaverShade` | `A99A85` | Pattern breaks in plaza slabs |
| `Stone` | `A79A87` | Podiums, fountain, planters |
| `ConcreteWarm` | `A8A08D` | Roof plant |
| `Terracotta` | `A86A50` | Warm building bases |
| `Mullion` | `3D4C54` | Frames, cornices, rails |
| `GlassFront` | `223F4E` | Shopfront glazing |
| `GlazedTeal` | `4E828D` | Curtain-wall towers |
| `AwningCoral` / `AwningTeal` / `AwningCream` | `C0563F` / `2F6F6B` / `D8C49A` | Canopies, banners, flags |
| `FoliageDeep` / `FoliageMid` / `FoliageLight` | `2C5538` / `4A7445` / `8AAE5C` | Tree canopy layers |
| `FlowerWarm` / `FlowerPink` | `E3A34A` / `D97E86` | Planter beds, stall goods |
| `BenchWood` | `8A6348` | Benches, stalls, tables |
| `MetalDark` | `28323A` | Poles, bins, frames |
| `HazardYellow` | `E7B33C` | Bollards, runway edge lights |
| `SignGreen` | `2E6B55` | Street and stall signage |

---

## 4. Form language

### Characters

- **Antboy** — layered copper carapace over a graphite undersuit, amber
  compound optics in dark sockets, two antennae, smaller helmet dome, solid
  central chest plate, reduced pauldrons, bicep bands, chunky hands and feet.
  The head and lenses were pulled in from the earlier toy-like proportions.
  Bones are authored at real joint locations; the mesh is skinned in the base
  GLB and rigged by `tools/rig_animate_antboy.py`.
- **Civilians** — soft lofted jackets, simple heads, two colourways (teal and
  brick). Faces stay abstract at gameplay distance.
- **Plaza raider / officer** — civilian body plus graphite helmet, shoulder
  shells, optics and antennae. Silhouette must stay distinct from civilians.

### Vehicles

- **Scout Coupe** — fastback loft, dark glasshouse, deep red metallic paint, a
  small ducktail instead of the earlier oversized wing, 0.68 m wheels with dark
  gunmetal rims, body-colour bumpers, black mesh grille with a slim steel
  surround, compact headlights in dark bezels, full-width taillight bar, door
  seams, mirrors and plates. Four exposed wheel pivots
  (`Wheel_FL/FR/RL/RR`), doors on front-edge pivots.
- **Bastion Tank** — welded hull, side armour tiles, narrower fenders, mud flaps,
  road wheels with bolts and hub caps, steel track edges, turret casting with
  stowage boxes, thermal sleeve, muzzle brake, smoke launchers, commander MG,
  periscopes, lifting eyes and visible hull/turret weld seams. White ID tiles.
  `CollisionGuide-noimp` is an **authoring guide only**; the `-noimp` suffix
  removes it at Godot import.
- **Hornet Gunship** — faceted fuselage, thicker canopy frames, fuselage panel
  seams, tail-boom bands, side unit marks, chin gun, sensor turret, rescue
  hoist, searchlight, skid wear plates and white rotor tip caps. `MainRotor` and
  `TailRotor` must remain named pivots.

### City kit

- Towers use a **podium → shaft → cornice → parapet → roof plant** stack.
  Facades alternate ribbon windows, punched windows and balconies; lit windows
  are sparse (roughly 1 in 11) so night reads as occupied, not neon.
- Street level is the priority: lit shopfronts, projecting awnings, entrance
  canopies, kerbs, gutters, zebra crossings, drains, benches, bins, signs,
  planters, bollards and a bus shelter.
- The hub plaza adds a tiered fountain with a copper beacon, four facing
  benches, two market stalls, a café terrace with umbrellas, banner poles, a
  tree avenue and lamps. Keep this density; the plaza is the showcase.
- Trees are 8-lobe, 10-sided canopies over a tapered trunk, instanced by the
  chunk (`park_tree`). Use the three foliage shades for depth; do not bake
  individual trees into sectors.

---

## 5. Scale, coordinates and physics

- **1 Blender/Godot unit = 1 metre.** Antboy is ≈1.9 m tall; civilians ≈1.8 m;
  the coupe is ≈4.3 m long; the tank is ≈5.8 m long and ≈2.5 m tall to the
  turret roof.
- **Godot is Y-up.** Blender is Z-up. Sector geometry maps cell
  `(x, y, z)` → Blender `(x, -z, y)`.
- **Cells are 256 m square**, indexed `(-2..2, -2..2)` = 25 chunks. The hub is
  `(0, 0)`; its plaza spans roughly `(149..197, 149..197)` in cell space.
  Detailed chunks stream in with 512 m proxies.
- **Ground is Y = 0** for each cell; foundations are separate collision boxes.
- **Collision is authored in `Cell.box`.** `solid=True` emits a `StaticBody3D`
  with a `BoxShape3D`; `climb=True` adds the body to the `climb_surface` group.
  `far=False` detail is omitted from the proxy, so keep walking surfaces and
  large props `far=True` or accept that they only collide at close range.
- **New street furniture is deliberately solid** where it matters: benches,
  planters, bins, bollards, stalls, tables, banner poles and shelter posts.
  Small trim and decals stay non-solid.
- **Node suffixes are contract.** `-noimp` removes authoring geometry at import;
  `-col` / `-colonly` follow Godot's standard import suffixes. Never rename a
  pivot that a script looks up.
- **Vehicles use their own physics**: coupe raycast suspension, tank ground
  contact/track rays, gunship lift and hover. Do not add imported rigid bodies
  to moving vehicle scenes.

---

## 6. Animation contract

All clips are authored at **30 fps** and exported as named glTF animations.
Track paths are repaired at runtime by `src/core/animation_paths.gd`.

### Antboy (`tools/rig_animate_antboy.py`)

| Clip | Frames | Seconds | Playback | Notes |
| --- | ---: | ---: | --- | --- |
| `idle` | 1–91 | 3.00 | Loop | Breathing, weight sway, head scan |
| `walk` | 1–31 | 1.00 | Loop | Contact/pass poses, arm counter-swing |
| `run` | 1–21 | 0.67 | Loop | Forward lean, larger stride |
| `climb` | 1–41 | 1.33 | Loop | Reach/pull cycle |
| `carry` | 1–61 | 2.00 | Loop | Arms forward, reduced sway |
| `jump` | 1–34 | 1.10 | One-shot | Crouch, launch, tuck, land |
| `attack` | 1–21 | 0.67 | One-shot | Wind-up, strike, settle |

### NPCs (`tools/rig_animate_npcs.py`)

Applies to `civilian_teal`, `civilian_brick`, `plaza_raider`,
`plaza_officer`.

| Clip | Frames | Seconds | Playback |
| --- | ---: | ---: | --- |
| `idle` | 1–91 | 3.00 | Loop |
| `walk` | 1–31 | 1.00 | Loop |
| `run` | 1–21 | 0.67 | Loop |
| `attack` | 1–21 | 0.67 | One-shot |

### Vehicles (`tools/rig_animate_vehicles.py`)

| Clip | Frames | Seconds | Playback | Owners |
| --- | ---: | ---: | --- | --- |
| `idle_engine` | 1–61 | 2.00 | Loop | Body/hull meshes |
| `move` | 1–31 | 1.00 | Loop | Body, wheels, tracks, rotor blades |
| `fire` | 1–13 | 0.40 | One-shot | Hull recoil; barrel kick |
| `turret_aim` | 1–61 | 2.00 | Loop | `TankTurret`, `TankBarrel` |
| `rotor_spin` | 1–31 | 1.00 | Loop | `MainRotor`, `TailRotor` |

**Rules**

- Idle/walk/run/climb/carry/turret/rotor clips must close on their final frame.
- Do not bake root translation into locomotion; the controller owns movement.
  Vertical hip offsets are allowed for bounce.
- Keep node names `AntboyRig`, `Root`, `Hips`, `Spine`, `Head`, `TankTurret`,
  `TankBarrel`, `MuzzleSocket`, `MainRotor`, `TailRotor`, `Wheel_*`, `Door_*`.

---

## 7. Lighting & atmosphere

The runtime look lives in `src/world/open_world/world_climate.gd` and
`world_climate.tscn`:

- Dynamic sun (peak ≈1.28 energy), warm at dusk; moon fill at night.
- Low ambient energy (≈0.46 day / 0.36 night) so shadows and copper highlights
  survive ACES tone mapping.
- Fog density ≈0.0021 clear, with aerial perspective; weather raises it.
- Glow is enabled for emissive lamps, visors and lit windows.
- Slight contrast/saturation adjustment (1.06 / 1.08) to stop the palette
  reading pastel.

The inspection bay (`src/core/boot.tscn`) is a darker studio so the PBR and
panel detail read:

- Warm key ≈2.6, cool rim ≈3.2, fill ≈0.9, camera fill ≈0.5.
- Top fill ≈0.2 (kept low so flat tank roofs and car roofs do not clip).
- Ambient ≈0.48, exposure ≈0.95, contrast ≈1.12, saturation ≈0.92.
- Darkened `bay_reflections.gdshader` softboxes so the tank, gunship and car do
  not mirror a white studio ceiling.
- A soft radial **contact shadow** plane under the turntable grounds the models.

Keep the mobile constraints: no SSAO/SSR dependency, no per-pixel procedural
materials that the renderer cannot evaluate.

---

## 8. Regeneration pipeline

Run from the repository root with the pinned Blender:

```bash
B=./.tools/blender-4.5.17-linux-x64/blender
# Equivalent on this machine: /home/rajath/.local/bin/blender

# Base hero assets (materials, Antboy, coupe, tank, gunship, world props)
$B --background --factory-startup --python-exit-code 1 --python tools/build_models.py

# Civilian / raider bases
$B --background --factory-startup --python-exit-code 1 --python tools/build_civilians.py
$B --background --factory-startup --python-exit-code 1 --python tools/build_plaza_raider.py

# Rig + animation clips (must run after the base models)
$B --background --factory-startup --python-exit-code 1 --python tools/rig_animate_antboy.py
$B --background --factory-startup --python-exit-code 1 --python tools/rig_animate_npcs.py
$B --background --factory-startup --python-exit-code 1 --python tools/rig_animate_vehicles.py

# Training props, then the 25 sectors / proxies / map / foundation
$B --background --factory-startup --python-exit-code 1 --python tools/build_training_models.py
$B --background --factory-startup --python-exit-code 1 --python tools/build_open_world.py
```

PBR maps are processed once into `assets/textures/pbr/processed/`. Re-import
after changing a texture; the GLBs do not need to be rebuilt for a texture-only
change.

Then re-import and run the regressions:

```bash
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . --import
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . --fixed-fps 60 \
  res://tests/phase_3_streaming.tscn --quit-after 1200
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . --fixed-fps 60 \
  res://tests/phase_4_vehicles.tscn --quit-after 1500
```

Export the Android build with:

```bash
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . \
  --export-debug Android build/Antboy-Simulator-v0.5.0-debug.apk
```

---

## 9. Visual QA

The inspection bay and world have dedicated screenshot harnesses so the art
pass can be checked without the editor.

**Heroes** — boots the inspection bay, hides the HUD, and captures all four
heroes:

```bash
./.tools/Godot_v4.7.2-stable_linux.x86_64 --path . \
  --display-driver x11 --rendering-driver opengl3 \
  --rendering-method gl_compatibility --audio-driver Dummy \
  --resolution 1400x900 --position 30,30 res://tests/_preview_heroes.tscn
```

Outputs `/tmp/opencode/hero_0.png` … `hero_3.png` (Antboy, coupe, tank,
gunship).

**World** — boots the open world and captures three views:

```bash
./.tools/Godot_v4.7.2-stable_linux.x86_64 --path . \
  --display-driver x11 --rendering-driver opengl3 \
  --rendering-method gl_compatibility --audio-driver Dummy \
  --resolution 1600x900 --position 30,30 res://tests/_preview_world.tscn
```

Outputs `/tmp/opencode/godot_world.png`, `godot_plaza.png` and
`godot_facade.png`.

Caveat: the Live Blender MCP session may be disconnected. Author and regenerate
through the headless scripts above; use the Godot preview harnesses for visual
inspection. Hide `-noimp` nodes in Blender previews because only Godot strips
them on import.

---

## 10. File map

| Path | Contents |
| --- | --- |
| `tools/build_models.py` | Palette, `material()`, Antboy, coupe, tank, gunship, stage/props |
| `tools/build_civilians.py` | Civilian base bodies |
| `tools/build_plaza_raider.py` | Raider / officer variants |
| `tools/build_open_world.py` | Sectors, façades, street kit, foliage, plaza, map atlas |
| `tools/rig_animate_antboy.py` | Antboy clips |
| `tools/rig_animate_npcs.py` | NPC clips |
| `tools/rig_animate_vehicles.py` | Vehicle clips |
| `assets/models/` | Runtime GLBs |
| `assets/textures/pbr/processed/` | 512 px runtime maps, panel and grime detail (the only PBR files shipped) |
| `pbr_source/` (external) | Raw CC0 PBR source sets, kept out of the export |
| `assets/shaders/bay_reflections.gdshader` | Darkened studio reflection sky |
| `src/core/surface_materials.gd` | Triplanar PBR overrides, glass/lens treatment |
| `src/core/boot.tscn` | Inspection bay lighting, backdrop, contact shadow |
| `tests/_preview_heroes.tscn` | Hero screenshot harness |
| `tests/_preview_world.tscn` | World screenshot harness |
| `src/world/open_world/` | World scene, climate, streaming |
| `src/world/chunks/free_roam/` | Generated sector `.tscn` + collision |
