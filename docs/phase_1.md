# Antboy Simulator · Phase 1

Import [project.godot](../project.godot) into Godot 4.4.1 or newer and press **F6** with [boot.tscn](../src/core/boot.tscn) open, or press **F5** from any scene. The inspection bay loads from a chunk scene. Select a model along the bottom and drag across the bay to rotate it. Graphics quality and the frame-rate target are stored in the local profile.

```sh
godot --path .
godot --path . -- --mock-ads
godot --path . -- --show-fps
```

The second command adds **Preview ad** in desktop debug builds. The third enables the live frame-rate display. **Dismiss** exercises the close path, and **Complete preview** exercises the mock reward callback. The preview affects the pause state and master bus while open and displays a status message when completed. UMP, native ad loading, live placements, and mobile export are Phase 6 work. [Poing Studios v5 documentation](https://poingstudios.github.io/godot-admob-plugin/5.0/)

## Project settings

| Setting | Phase 1 value |
| --- | --- |
| Main scene | `res://src/core/boot.tscn` |
| Renderer | Mobile with Vulkan on the tested desktop |
| Window | 1280 × 720 design viewport, canvas-item stretch, expand aspect, either landscape orientation on handhelds |
| Timing | 60 Hz physics with interpolation and a default 60 FPS render cap |
| Frame-rate targets | 30, 60, 90, 120 |
| Quality presets | Low uses 70% resolution and no key-light shadow. Medium uses 85% and one shadow map. High uses 100%, one shadow map, and 2× MSAA. |
| Physics layers | 1 World, 2 Player, 3 Vehicles, 4 NPCs, 5 Projectiles, 6 Interactables, 7 Sensors |
| Audio | Master, UI, Engines, Combat, Ambience |
| GDScript | Errors for untyped or inferred declarations and unsafe calls, casts, and member access. JSON type checks precede guarded conversions. |

The viewport scaling, mesh LOD threshold, and MSAA settings are applied at runtime. The bay's key light uses one shadow map with a 23 m range. ASTC and ETC2 texture import support is enabled. The 60 FPS setting is a target. Android and iOS frame times still require measurement on target devices. [Godot project settings](https://docs.godotengine.org/en/4.4/classes/class_projectsettings.html) · [Godot resolution scaling](https://docs.godotengine.org/en/4.4/tutorials/3d/resolution_scaling.html)

## Folder tree

```text
res://
├── project.godot
├── assets/
│   ├── audio/          Bus layout and original UI cue
│   ├── fonts/          Barlow Condensed and its OFL license
│   ├── models/         Six original Blender-authored GLBs
│   └── shaders/        Static studio reflection lighting
├── docs/
│   └── phase_1.md
├── src/
│   ├── core/           Boot scene, game state, save data, pools, wanted and audio
│   ├── monetization/   Desktop mock and pause/mute routing
│   ├── npcs/
│   ├── player/
│   ├── ui/             Inspection bay theme
│   ├── vehicles/
│   ├── weapons/
│   └── world/         Chunk definitions, streamer, and inspection bay chunk
└── tools/
    └── build_models.py
```

## Scene trees

The following trees match the [boot scene](../src/core/boot.tscn) and [chunk scene](../src/world/chunks/inspection_bay.tscn). `Chunks` starts empty. The streamer adds the bay below it after the asynchronous request finishes. `ModelPivot` holds the selected imported GLB.

```text
InspectionBay (Node3D, boot.gd, Always)
├── BackdropLayer (CanvasLayer, layer −1)
│   └── Backdrop (TextureRect)
├── Environment (WorldEnvironment)
├── KeyLight (DirectionalLight3D)
├── RimLight (OmniLight3D)
├── FillLight (OmniLight3D)
├── Chunks (Node3D, Pausable)
├── ModelPivot (Node3D)
├── InspectionCamera (Camera3D)
└── HUD (CanvasLayer)
    └── Root (Control)
        ├── OrbitSurface (Control)
        ├── TextBackdrop (TextureRect)
        ├── SafeContent (Control)
        │   ├── Brand (Label)
        │   ├── Settings (HBoxContainer)
        │   │   ├── MockAd (Button)
        │   │   ├── Quality (OptionButton)
        │   │   ├── FrameRate (OptionButton)
        │   │   └── Pause (Button)
        │   ├── Details (VBoxContainer)
        │   │   ├── Role (Label)
        │   │   ├── Subject (Label)
        │   │   └── Description (Label)
        │   ├── Tray (PanelContainer)
        │   │   └── ModelButtons (HBoxContainer)
        │   │       ├── Antboy (Button)
        │   │       ├── Coupe (Button)
        │   │       ├── Tank (Button)
        │   │       └── Helicopter (Button)
        │   ├── Footer (VBoxContainer)
        │   │   ├── OrbitHint (Label)
        │   │   └── FPS (Label)
        │   └── Status (Label)
        └── Modal (ColorRect)
            └── Center (CenterContainer)
                └── Panel (PanelContainer)
                    └── Content (VBoxContainer)
                        ├── Title (Label)
                        ├── Description (Label)
                        └── Actions (HBoxContainer)
                            ├── MockComplete (Button)
                            └── MockDismiss (Button)

InspectionBayChunk (Node3D)
└── Bay (inspection_bay.glb instance)
```

## Autoloads and call sites

| Autoload | Phase 1 contract |
| --- | --- |
| [SaveManager](../src/core/save_manager.gd) | `get_profile()` gives an editable snapshot. `commit_profile(snapshot)` checks its revision, writes a temporary file and renames it into place, then emits `profile_saved`. Version 1 values load with current defaults. A backup can recover an unreadable primary file. |
| [GameManager](../src/core/game_manager.gd) | Manages boot, menu, play, pause, summary, and respawn states. Use `set_pause_reason(owner, enabled)` for independent pause owners. Graphics and frame-rate setters apply live settings. |
| [AudioManager](../src/core/audio_manager.gd) | Preallocates four UI voices and six spatial voices per spatial bus. `play_ui` and `play_spatial` report saturation. `set_mute_reason` preserves the Master bus state across overlapping mute owners. |
| [PoolManager](../src/core/pool_manager.gd) | `prewarm(id, scene, capacity)` builds a fixed pool. Pooled roots extend [PooledActor](../src/core/pooled_actor.gd) and can reset state on `acquired` and `released`. `acquire` adds a pooled node to the tree and returns null at capacity. `release` defers removal so contact callbacks can return actors safely. Use `dispose_pool` after all actors have been returned. |
| [WorldStreamer](../src/world/world_streamer.gd) | Bind a `Node3D` and an array of [chunk definitions](../src/world/chunk_definition.gd). Feed the player's position in world space to `set_focus`. The streamer uses 256 m X/Z cells, a two-request cap, and a one-install-per-frame budget. A live detail or proxy scene stays visible until the replacement is ready. The inspection bay uses one detail cell. |
| [WantedManager](../src/core/wanted_manager.gd) | Feed `report_incident` and `report_sighting` to accumulate heat and keep a last known position. `dispatch_requested` issues budgeted requests for foot police, patrol cars, SWAT, tanks, and helicopters. The future spawn consumer reports successful deployment and release with `unit_entered` and `unit_exited`. |
| [AdManager](../src/monetization/ad_manager.gd) | Desktop debug mock enabled by `--mock-ads`. Fullscreen requests acquire pause and mute reasons and close only on their active request ID. Interstitial mocks check transition state, the saved entitlement, a 150-second cooldown, and the post-reward gap. Mock reward callbacks carry an ID and can fire once per request. |

Save data lives under `user://antboy-profile.json`. The schema includes upgrades, unlocked powers, garage vehicles, discovered zones, mission checkpoints, cash, XP, graphics preferences, and the cached `ads_removed` entitlement. [Godot background loading](https://docs.godotengine.org/en/4.4/tutorials/io/background_loading.html)

## Blender and GLB setup

The [Blender source script](../tools/build_models.py) creates the geometry, PBR materials, joints, and pivots from scratch. Blender 4.5 LTS was used to produce the checked-in GLBs. Regenerate them from the project directory with the command below, then reimport in Godot.

```sh
blender --background --factory-startup --python-exit-code 1 --python tools/build_models.py
```

Use meters, Blender +Z up, and Blender +Y forward. The exporter converts the runtime axes to Godot +Y up and −Z forward. Keep dynamic part origins on their hinges, child the visible meshes to the pivots, and apply object scales before export. The source script runs inside Blender and can also be imported into a Blender Python Console. To open a single editable model, call the corresponding `build_*` function in a new Blender scene. Save the resulting scene as `.blend` for hand edits.

| Asset | Rig and pivot contract |
| --- | --- |
| [antboy.glb](../assets/models/antboy.glb) | Feet rest at the origin. `AntboyRig` contains a 16-bone skin. The hierarchy starts at `Root → Hips → Spine → Head`. The arms branch from `Spine` and the legs branch from `Hips`. Right and left use `.R` and `.L` suffixes. `AntboyBody` is skinned to the skeleton, with rigid plate weights and overlapping joint pieces. Use the GLB as the visual child of the future player collision body. |
| [car.glb](../assets/models/car.glb) | `Wheel_FL`, `Wheel_FR`, `Wheel_RL`, and `Wheel_RR` are centered on the hubs. The local X axis is the roll axis. Apply steering around Y on the front wheels. `Unibody-convcol` demonstrates the convex hull import. |
| [tank.glb](../assets/models/tank.glb) | `TankTurret` yaws around its local Y axis. Its child `TankBarrel` pitches around local X. `MuzzleSocket` sits at the end of the bore. `CollisionGuide-noimp` is an authoring guide. |
| [helicopter.glb](../assets/models/helicopter.glb) | `MainRotor` spins around local Y. `TailRotor` spins around local X. The bay rotates both pivots independently. |
| [road_barrier.glb](../assets/models/road_barrier.glb) | `ConcreteCasting-col` creates a static trimesh collision under the visible mesh. |
| [inspection_bay.glb](../assets/models/inspection_bay.glb) | `Deck-col` creates a static trimesh for the floor. The turntable, guide lights, and hangar panels are batched visual meshes. The inspection scene uses a static reflection sky with warm key and cool rim highlights. |

For moving vehicles, use primitive or convex shapes owned by the vehicle's rigid body. The imported convex hull in the visual demo is attached to an imported static body. Remove that child when moving the collision shape into the vehicle scene. For static geometry, `-col` retains the render mesh, `-colonly` creates a collision-only mesh, and `-noimp` removes authoring nodes. [Godot import suffixes](https://docs.godotengine.org/en/4.4/tutorials/assets_pipeline/importing_3d_scenes/node_type_customization.html)

The GLBs use material colors, emissive optics, and metallic/roughness values. Godot's imported mesh LOD generation is enabled. For textured assets, pack base color into a shared sRGB atlas and ambient occlusion, roughness, and metallic into the red, green, and blue channels of a linear ORM atlas. Use up to 1024 px for heroes and vehicles and 512 px for props. Generate UV2s on static chunk meshes intended for lightmap baking.

| Asset | Render triangles | Material surfaces |
| --- | ---: | ---: |
| Antboy | 6,956 | 6 |
| Street coupe | 2,768 | 24 |
| Tank | 8,984 | 23 |
| Helicopter | 5,216 | 21 |
| Road barrier | 764 | 2 |
| Inspection bay | 2,664 | 8 |
