# Asset Upgrade Manifest

Generated during Phase 1 audit. Source of truth: GLB JSON chunks + `src/` scene/script references.

## Toolchain

| Tool | Status at audit | Resolution |
| --- | --- | --- |
| Blender | Not on PATH | Portable Blender 4.5 LTS installed in `.tools/` (no root required) |
| Godot | Not on PATH | Portable Godot 4.7.2 installed in `.tools/` (matches `config/features="4.7"`) |
| Blender MCP | No MCP server connected | Direct headless `blender --background --python` pipeline used (same `bpy` API a socket MCP drives) |
| Godot MCP | No MCP server connected | Direct headless `godot --headless` import/run used |

> MCP servers are **not** present in this session: `list_mcp_resources` returned zero servers and
> `~/.config/opencode/opencode.jsonc` contains no `mcp` block. The pipeline below is functionally
> equivalent and reproducible. An MCP config can be added later for interactive sessions; this
> run intentionally used the headless CLIs so it is fully reproducible.

## Existing 3D assets (27 GLBs)

| Asset | Tris | Skin | Animations | Used by | Upgrade |
| --- | ---: | :--: | --- | --- | --- |
| `antboy.glb` | 8,172 | 16-bone | **none** | `player/antboy.tscn` | Keep rig/weights. Added `idle, walk, run, jump, climb, carry, attack` clips; driven by `AnimationPlayer`. |
| `car.glb` | 5,976 | node pivots | **none** | `raycast_car`, `throwable_car` | Added `idle_engine, move, fire` body clips; wheels stay procedural. |
| `tank.glb` | 9,284 | node pivots | **none** | `battle_tank` | Added `idle_engine, move, fire, turret_aim`; turret/barrel stay procedural. |
| `helicopter.glb` | 5,568 | node pivots | **none** | `attack_helicopter` | Added `idle_engine, move, fire, rotor_spin`; rotor uses a dedicated `AnimationPlayer`. |
| `civilian_teal.glb` | 840 | 20-bone | `idle, walk, run, attack` | `civilian.tscn` | Added humanoid armature + automatic weights. |
| `civilian_brick.glb` | 840 | 20-bone | `idle, walk, run, attack` | `downtown_civilians.tscn` | Same armature/clips. |
| `plaza_raider.glb` | 1,116 | 20-bone | `idle, walk, run, attack` | `plaza_enemy.tscn` | Added armature + same clips. |
| `plaza_officer.glb` | 992 | 20-bone | `idle, walk, run, attack` | officer role | Added armature + same clips. |
| `soldier_ant.glb` | 592 | **none** | **none** | `swarm_ant.tscn` | Low-poly prop; keep static, optional scuttle clip later. |
| `practice_target.glb` | 592 | **none** | **none** | training | Static prop; no rig needed. |
| `cargo_crate`, `training_barrel` | 660 ea | — | — | training | Static props; no rig needed. |
| `road_barrier`, `inspection_bay`, `training_course`, `civic_motor_pool` | — | — | — | world | Static set dressing; no rig needed. |
| `bio_pulse.glb` | 148 | — | — | projectile | VFX; no rig needed. |
| `world/*` (44 chunks/props) | 8–17k | — | — | streaming | Static; no rig needed. |

## Execution order

1. **Player** — `antboy.glb` clips + `AnimationTree` wiring in `antboy_pose.gd` (public API preserved).
2. **Vehicles** — `helicopter.glb`, `tank.glb`, `car.glb` cosmetic clips + script hooks.
3. **NPCs/Props** — civilians + plaza enemies get armatures and locomotion clips; static props untouched.

## Implementation notes

- **NLA export isolation:** Blender's `NLA_TRACKS` exporter samples live tracks on
  sibling objects. `tools/rig_animate_vehicles.py` mutes every track before export so
  tank turret/barrel and helicopter rotor tracks do not bleed into body clips.
- **Godot importer track union:** for non-skinned node animations Godot copies every
  track into every clip. `BaseVehicle._prune_animation_tracks()` removes turret/rotor
  tracks from clips that must stay procedural, and keeps the exclusive clip limited
  to those nodes.
- **Rotor player parenting:** the copied rotor library is parented beside the source
  `AnimationPlayer` under `Visual`, so its relative track paths resolve.
- **NPC rigs:** `tools/rig_animate_npcs.py` adds `Root/Hips/Spine/Chest/Neck/Head`,
  shoulders/arms/hands, and thigh/shin/foot bones, auto-weights each existing mesh,
  and restores the original `Arm_L/R`, `Leg_L/R` pivots for script compatibility.
  Unweighted vertices are filled from the nearest allowed bone and all weights are
  normalized.
- **NPC states:** `civilian.gd` and `plaza_enemy.gd` switch `idle/walk/run` by speed;
  enemies play `attack` across the windup window. The old pivot animation remains as
  a fallback when a clip is missing.

## Verification

```bash
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . --import
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . -s res://tools/verify_clip_motion.gd
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . -s res://tools/verify_npc_clips.gd
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . res://tests/phase_4_vehicles.tscn --quit-after 1200
./.tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . res://tests/plaza_combat.tscn --quit-after 600
```

Expected: `RESULT PASS`, `PHASE 4 VEHICLE CHECKS PASSED`, `PLAZA COMBAT PASSED`,
and no `AnimationMixer ... couldn't resolve track` warnings.

## Safety

- Existing `.tscn`/`.gd` are never deleted; changes are additive and committed to git where possible.
- Node names used by scripts (`MainRotor`, `TailRotor`, `TankTurret`, `TankBarrel`, `MuzzleSocket`,
  `Wheel_*`, `Door_*`, `Arm_L/R`, `Leg_L/R`) are preserved.
- Every rigged GLB keeps its authored origin/scale and Godot `-Z` forward convention.
- Looping clips have identical first/last keys.
