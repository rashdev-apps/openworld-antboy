# Phase 4 · Vehicles

Open **Free Roam** from the inspection bay. The Civic Motor Pool sits south of the spawn in Downtown, just past the plaza fountain. The Scout Coupe, Bastion Tank, and Hornet Gunship are parked in marked bays facing the gunnery targets. The tank and helicopter appear on the radar and full map.

## Controls

| Vehicle | Touch | Desktop |
| --- | --- | --- |
| Enter or exit | Tap the vehicle prompt. | Press **R**. |
| Scout Coupe | Steer with the left stick. Hold **Gas** or **Reverse** with your right thumb. **Brake**, **Nitro**, and **Fire** are above the pedals. | **WASD** to drive, **Space** to brake, **Q** for nitro, **F** to fire. |
| Bastion Tank | Move the stick sideways at idle to pivot. Drag on the right to aim the independent turret. Use **Cannon** and **Coax MG** to fire. | **WASD** to drive or pivot, right-drag to aim, **Space** to brake, **F** for the cannon, **X** for the MG. |
| Hornet Gunship | Tilt with the stick. Use **Turn L** and **Turn R** to yaw. Drag the **Lift** slider and release to hover. Aim with a right-side drag, then use **Lock**, **Missiles**, or **Minigun**. Holding **Missiles** acquires and fires on a target when ready. | **WASD** to tilt, **Q/E** to yaw, **Space/C** to climb or descend, **G** to acquire a lock, **F** for the minigun, **X** for missiles. |

Normal- or Micro-sized Antboy can board. Slow to walking speed before exiting a ground vehicle. Land the helicopter or hover close to clear ground before attempting to exit. A wreck ejects the rider and restores Antboy's normal collisions and camera. Returning to Civic Plaza or fast-travelling dismounts Antboy and leaves the vehicle parked where he left it.

## Scene trees

```text
OpenWorld (Node3D) · src/world/open_world/open_world.tscn
├── SurfaceFoundation
├── Chunks
├── Landmarks
├── Vehicles (Node3D) · src/vehicles/civic_motor_pool.tscn
│   ├── ScoutCoupe → raycast_car.tscn
│   ├── BastionTank → battle_tank.tscn
│   ├── HornetGunship → attack_helicopter.tscn
│   ├── GunneryRange (Node3D)
│   │   ├── TargetWest → practice_target.tscn
│   │   ├── TargetCenter → practice_target.tscn
│   │   └── TargetEast → practice_target.tscn
│   ├── ParkingMarkings → civic_motor_pool.glb
│   └── TestingRangeSign (Label3D)
├── Climate
├── Antboy
│   └── CameraRig
│       └── Yaw/Pitch/SpringArm/Camera
├── Navigation
├── GPSBeacon
├── HUD
│   └── Controls/Safe
│       ├── Identity/Armor, Telemetry
│       ├── Nav/VehicleUse
│       └── VehicleActions
│           ├── AltitudeGroup/AltitudeTitle, Collective
│           ├── AirSteering/YawLeft, YawRight, VehicleLock
│           └── Weapons/VehicleBoost, VehicleBrake, VehicleSecondary, VehiclePrimary
└── WorldMapHUD

RaycastCar (RigidBody3D)
├── Visual → car.glb
├── BrakeGlow (OmniLight3D)
├── Headlights/Left, Right (SpotLight3D)
├── Hull (CollisionShape3D)
├── Seat, ExitLeft, ExitRight, Chase, Gun (Marker3D)
├── Suspension/FrontLeft, FrontRight, RearLeft, RearRight (Marker3D)
├── HitReceiver (VehicleHitReceiver)
├── Smoke, Flame (CPUParticles3D)
└── Engine (AudioStreamPlayer3D)

BattleTank (RigidBody3D)
├── Visual → tank.glb
├── MapMarker (WorldMapMarker)
├── Hull, TurretBounds (CollisionShape3D)
├── Seat, ExitLeft, ExitRight, Chase (Marker3D)
├── Suspension/Contact1 … Contact8 (Marker3D)
├── HitReceiver (VehicleHitReceiver)
├── Smoke, Flame (CPUParticles3D)
└── Engine (AudioStreamPlayer3D)

AttackHelicopter (RigidBody3D)
├── Visual → helicopter.glb
├── MapMarker (WorldMapMarker)
├── MainRotorBlur, TailRotorBlur (MeshInstance3D)
├── Cockpit, Skids, Tail, Pods (CollisionShape3D)
├── Seat, ExitLeft, ExitRight, Chase, Minigun, RocketPod (Marker3D)
├── HitReceiver (VehicleHitReceiver)
├── Smoke, Flame (CPUParticles3D)
└── Engine (AudioStreamPlayer3D)

VehicleProjectile (PooledActor)
└── Tracer (MeshInstance3D)

VehicleBurst (PooledActor)
├── Flash (MeshInstance3D)
└── Sparks (CPUParticles3D)
```

## Blender assets and pivots

The authored models face **+Y in Blender** and **−Z in Godot** after the glTF Y-up conversion. The GLB origins sit at asset ground level. Each vehicle scene offsets its Visual relative to the rigid body's center and places its own primitive collision shapes and gameplay markers. Collision suffixes let the same assets work in the inspection bay and training scenes.

| GLB | Triangles | Pivots and import details |
| --- | ---: | --- |
| `car.glb` | 2,768 | The four `Wheel_FL/FR/RL/RR` pivots use local X for roll and local Y for steering. `Door_L` and `Door_R` pivot about their front edges. Side geometry and handles are children of the door pivots. `Unibody-convcol` is available to the display import. |
| `tank.glb` | 8,996 | `TankTurret` traverses around local Y. `TankTurret/TankBarrel` elevates around local X and translates back on recoil. Its `MuzzleSocket` points down local −Z. `CollisionGuide-noimp` is the authoring guide. Track collisions and tractive force come from the ground contact rays. |
| `helicopter.glb` | 5,216 | `MainRotor` spins around local Y and `TailRotor` around local X. Two matching scene meshes add procedural blur at operating speed. |
| `civic_motor_pool.glb` | 504 | `PaintedVehicleBays` is a static batch containing the three bay outlines and the helipad marking. |

`tools/build_models.py` generates the GLBs in Blender. `tools/build_vehicle_audio.py` generates the original mono engine and combat sounds, and `tools/build_vehicle_fx.py` generates the particle opacity mask.

## Runtime integration

- `BaseVehicle` owns parked, AI, boarding, driven, leaving, and wrecked states. `assign_ai()` hands the vehicle a pilot and `pilot_displaced` signals a hijack. The player and an AI driver use the same typed `VehicleCommand`.
- `VehicleDirector` owns seat transitions and the existing spring-arm camera. It lives above the streamed sectors so an occupied vehicle survives sector changes. The HUD is part of the existing safe-area canvas layer and shares the camera used for the minimap heading and weapon aiming.
- `SuspensionVehicle` caches its wheel rays and uses `PhysicsDirectBodyState3D` for chassis forces. Opposing track forces pivot the tank and contact damage affects breakable props. The gunship uses cyclic tilt, yaw torque, and a collective-controlled altitude hold.
- The weapon pool prewarms 36 projectiles and 20 effects during Free Roam startup. Shots sweep each physics step. The cannon applies recoil and radius damage. Missiles require line of sight and a lock. The pools reclaim active shots and effects on return to the inspection bay.
- Hull and armor use the shared `AntboyTarget` damage interface. Smoke and flame indicate damage thresholds, and the coupe can lose doors and wheels. Giant Antboy can still lift parked vehicles.

## Verification

Run the vehicle and streaming regression scenes using Godot 4.4 or later.

```sh
godot --headless --fixed-fps 60 res://tests/phase_4_vehicles.tscn
godot --headless --fixed-fps 60 res://tests/phase_3_streaming.tscn
```

The vehicle checks cover the touch and keyboard entry paths, AI takeover, ground acceleration, tank pivot turns and cannon hits, touch lift, hover, landing, missile damage, armor, and ejection. Device performance and physical touchscreen testing require Android and iOS hardware.
