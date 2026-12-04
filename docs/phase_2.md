# Antboy Simulator · Phase 2

Open [project.godot](../project.godot), press **F5**, and choose **Training yard** in the inspection bay. You can also run [training_yard.tscn](../src/world/training/training_yard.tscn) directly with **F6**. **Bay** returns to model inspection. **Restart** resets the player, energy, props, targets, and deployed powers.

| Action | Touch | Desktop |
| --- | --- | --- |
| Move | Drag on the left half of the screen | WASD |
| Look and aim | Drag on the right half of the screen | Hold the right mouse button and drag |
| Jump and super-leap | Tap **Jump** while grounded or airborne | Space |
| Surface climbing | Tap **Climb**, then move toward a marked surface | C |
| Size shift | Tap **Size** | V |
| Melee combo | Tap **Melee** in succession | F |
| Lift or throw | Face a prop and tap **Grab**, then tap **Throw** | E |
| Pheromone dash | Tap **Dash** | Q |
| Bio-blast | Aim the reticle and tap **Blast** | X |
| Ant swarm | Tap **Swarm** | G |
| Pause or resume | Tap **Pause** or **Resume** | Escape |

The floating joystick and orbit each reserve their touch index, so a third finger can activate powers. The HUD resolves action buttons before assigning a touch to the joystick or camera. Touch controls respect the display safe area.

## Training route

- Approach the tower and keep moving forward to climb the wall and round the lip onto the roof. Jumping from the top can trigger ragdoll recovery on a hard landing.
- Enter the open side of the overhang, face its back wall, and keep moving forward to climb onto the underside. **Jump** pushes away from the active surface.
- Cycle **Normal → Giant → Micro → Normal**. The Micro passage blocks growth until there is capsule clearance. Giant form can lift the parked coupe. Crates, the barrel, and the movable dummy offer lighter throws.
- Try the combo and bio-blast on the sensor targets. The blast stuns on contact and adds three acid damage ticks. The pooled ants seek visible receivers, pursue them along the ground, and apply repeated bites before expiring.

## Scene trees

The trees below match the saved [player scene](../src/player/antboy.tscn), [HUD scene](../src/ui/antboy_hud.tscn), and [training yard scene](../src/world/training/training_yard.tscn).

~~~text
Antboy (CharacterBody3D · antboy.gd)
├── Capsule (CollisionShape3D)
├── Suit (Node3D · antboy_pose.gd)
│   └── Visual (antboy.glb instance)
├── CameraRig (Node3D · antboy_camera.gd)
│   └── Yaw (Node3D)
│       └── Pitch (Node3D)
│           └── SpringArm (SpringArm3D)
│               └── Camera (Camera3D)
└── Powers (Node · antboy_powers.gd)

HUD (CanvasLayer · Always)
└── Controls (Control · antboy_hud.gd)
    └── Safe (Control)
        ├── Identity (VBoxContainer)
        │   ├── Title (Label)
        │   ├── State (Label)
        │   └── Energy (ProgressBar)
        ├── Nav (HBoxContainer)
        │   ├── Bay (Button)
        │   ├── Restart (Button)
        │   └── Pause (Button)
        ├── Actions (VBoxContainer)
        │   ├── Powers (HBoxContainer)
        │   │   ├── Swarm (Button)
        │   │   ├── Blast (Button)
        │   │   ├── Dash (Button)
        │   │   └── Size (Button)
        │   └── Movement (HBoxContainer)
        │       ├── Grab (Button)
        │       ├── Climb (Button)
        │       ├── Melee (Button)
        │       └── Jump (Button)
        ├── ControlTip (Label)
        ├── Notice (Label)
        └── PausedText (Label)

TrainingYard (Node3D · training_yard.gd)
├── Environment (WorldEnvironment)
├── Sun (DirectionalLight3D)
├── Course (training_course.glb instance)
├── Terrain (Node3D)
│   ├── Slab, WestWall, EastWall, NorthWall, SouthWall (StaticBody3D)
│   ├── ClimbTower, CanopyWall, CanopyRoof (StaticBody3D, climb_surface)
│   └── PassageRoof, PassageLeft, PassageRight, StepSample (StaticBody3D)
│       Each terrain body has one Bounds (CollisionShape3D) child.
├── Signs (Node3D)
│   └── WallClimb, Overhang, MicroPassage (Label3D)
├── Targets (Node3D)
│   └── CenterTarget, WestTarget, EastTarget (practice_target.tscn instances)
├── Props (Node3D)
│   ├── NearCrate, FarCrate (cargo_crate.tscn instances)
│   ├── Barrel (training_barrel.tscn instance)
│   ├── ThrowableDummy (throwable_dummy.tscn instance)
│   └── TrainingCoupe (throwable_car.tscn instance)
├── Antboy (antboy.tscn instance)
└── HUD (antboy_hud.tscn instance)
~~~

Active projectiles and ants are attached below the **PoolManager** autoload. The remaining saved scene roots and their children are listed below.

| Scene | Root and children |
| --- | --- |
| [BioProjectile](../src/player/bio_projectile.tscn) | BioProjectile (Node3D) → Visual (bio_pulse.glb) |
| [SoldierAnt](../src/player/swarm_ant.tscn) | SoldierAnt (Node3D) → Visual (soldier_ant.glb) |
| [PracticeTarget](../src/world/training/practice_target.tscn) | PracticeTarget (StaticBody3D) → Hitbox (CollisionShape3D), Visual (practice_target.glb), Readout (Label3D), HitReceiver (AntboyTarget) |
| [CargoCrate](../src/world/training/cargo_crate.tscn) and [TrainingBarrel](../src/world/training/training_barrel.tscn) | RigidBody3D · ThrowableProp → Bounds (CollisionShape3D), Visual (crate or barrel GLB) |
| [TrainingCoupe](../src/world/training/throwable_car.tscn) | TrainingCoupe (RigidBody3D · ThrowableProp) → Bounds (CollisionShape3D), Visual (car.glb) |
| [ThrowableDummy](../src/world/training/throwable_dummy.tscn) | ThrowableDummy (RigidBody3D · ThrowableProp) → Bounds (CollisionShape3D), Visual (practice_target.glb), HitReceiver (AntboyTarget) |

## Controller and collision

- The kinematic player uses grounded movement for running and jumping. A leading set of rays, lateral support rays, and edge probes detect concave and convex transitions. Climb-capable colliders are on World or Vehicles and in the **climb_surface** group. Moving supports use an anchor in the support body's local space. The visual basis and camera orbit interpolate through surface changes with quaternion-based rotation. [Player script](../src/player/antboy.gd) · [Godot CharacterBody3D](https://docs.godotengine.org/en/4.4/classes/class_characterbody3d.html)
- The size factors are **0.32**, **1.0**, and **2.35**. The capsule, spring-arm length, step height, jump speed, and movement speed follow the size tween. Capsule growth is checked against the target pose every physics tick. Throw strength uses the effective mass of a 76 kg baseline scaled by the cube of the size factor.
- The camera casts a lateral clearance ray before applying its shoulder offset. A sphere on the spring arm limits boom length against walls and props. [Camera script](../src/player/antboy_camera.gd) · [Godot SpringArm3D](https://docs.godotengine.org/en/4.4/classes/class_springarm3d.html)
- The ability pools warm **10 projectiles** and **12 ants** during player setup. A deployment uses up to six grounded ants. Ants steer and avoid local obstructions and choose a visible target periodically. Map-scale navigation and faction AI belong to Phase 5. [Powers script](../src/player/antboy_powers.gd)
- Attach an **AntboyTarget** named **HitReceiver** under a combat collider to receive hits. Assign independent throwable bodies to the **antboy_throwables** group. [Target component](../src/player/antboy_target.gd) · [Throwable body](../src/world/training/throwable_prop.gd)
- The pose driver creates **PhysicalBoneSimulator** beneath the suit's imported **Skeleton3D**. Its children are physical bones for Hips, Spine, Head, UpperArm_L/R, Forearm_L/R, Thigh_L/R, and Shin_L/R, each with a capsule. On impact, the camera follows the simulated pelvis until the controller can recover at a clear floor position and blend back to the animated pose. [Pose script](../src/player/antboy_pose.gd) · [Godot PhysicalBoneSimulator3D](https://docs.godotengine.org/en/4.4/classes/class_physicalbonesimulator3d.html)

## Original GLB source and pivots

Run the Blender exporter from the project directory. [Training asset source](../tools/build_training_models.py)

~~~sh
blender --background --factory-startup --python-exit-code 1 --python tools/build_training_models.py
~~~

| Model | Pivot and rig |
| --- | --- |
| antboy.glb | Reuses the original skinned 16-bone suit. Its authored origin is at the feet. The controller origin is at the center of its collision capsule and offsets the suit by half the current capsule height. |
| training_course.glb | Origin matches the yard scene at ground level. Render meshes are authored at their world positions. Static collision shapes are declared in the yard scene. Distant ridges are visual geometry. |
| practice_target.glb | Feet at the origin and the sensor disc points toward Godot +Z, facing the start. The movable dummy instance offsets the same mesh to put its rigid-body origin inside the torso. |
| cargo_crate.glb, training_barrel.glb | Origin at the center of mass. Each has a matching primitive collision shape in its Godot wrapper scene. |
| soldier_ant.glb | Ground contact at the root and model forward along Godot −Z. The pooled wrapper turns with the travel heading and animates a stride bounce. |
| bio_pulse.glb | Origin at the projectile sweep point, with the bright tip pointing along Godot −Z. |
| car.glb | Reuses the coupe from the bay. The throwable wrapper replaces the imported static chassis collider with a box on its rigid body. The wheel pivots are available for Phase 4. |
