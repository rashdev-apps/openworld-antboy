# Antboy Simulator · Phase 3

Open [project.godot](../project.godot), press **F5**, and choose **Free roam**. Antboy starts on the Civic Plaza travel pad. **Bay** returns to the model inspection scene and **Return** takes Antboy back to the plaza.

- Tap the radar or press **M** to open the map. Tap or click to set a waypoint. Drag to pan, pinch or scroll to zoom, or use the zoom buttons.
- Tap a travel point to select it and plot a route. Walk within 23 m of the point on its level to unlock **Fast travel**. The game saves the unlock and the zone discovery.
- Open **Surface / Tunnels** to change the displayed level. On the tunnel map, tap near a passage to snap to a walkable route. The roadside ramps link the two levels in the same world scene.
- Switch **Beacon on / off** to control the in-world GPS marker. **Clear waypoint** removes the route and **Recenter** brings the map back to the player.
- **Clear**, **Fog**, and **Rain** cycle through the weather modes. **Change time** jumps between daylight and night. In free roam, the clock and weather also advance automatically.

## Districts

| District | Landmarks and gameplay |
| --- | --- |
| Downtown | Civic Plaza, climbable glass and stone towers, sidewalks, crossing markings, destructible street crates, and a parked coupe with automatic headlights |
| Military Airbase | Airfield Gate, marked taxi strips, hangars, helipads, and a radar tower |
| Backyard & Park | Garden Gate, suburban homes, planted yards, trees, and grass that towers over Micro Antboy |
| Industrial Docks | Freight Quay, warehouses, container stacks, cranes, and the waterfront |
| Ant Colony | Two walk-in ramps, a corridor crossing two sectors, a lit side chamber, and the underground travel pad |

The surface spans 1,280 m × 1,280 m. Its 25 sectors use a 256 m X/Z grid, including sectors with negative coordinates. The colony runs below two southern sectors. Fast travel landing positions and map labels come from the same layout resource. [World layout](../src/world/open_world/world_layout.tres)

## Scene trees

The free-roam root references the same Antboy and touch controls used by the training yard. Weather and map controls are owned by this scene. [Open world scene](../src/world/open_world/open_world.tscn)

~~~text
OpenWorld (Node3D · open_world.gd)
├── SurfaceFoundation (surface_foundation.tscn · StaticBody3D)
│   ├── Sector floor shapes (CollisionShape3D)
│   └── North, South, West, East (CollisionShape3D)
├── Chunks (Node3D · populated by WorldStreamer)
├── Landmarks (Node3D)
│   └── station, airfield, park_gate, freight, nest (runtime StaticBody3D)
│       ├── CollisionShape3D
│       └── travel_pad.glb instance
├── Climate (world_climate.tscn · Node3D)
│   ├── WorldEnvironment (WorldEnvironment)
│   ├── Sun (DirectionalLight3D)
│   ├── Moon (DirectionalLight3D)
│   ├── Rain (GPUParticles3D)
│   └── NearLamps (Node3D)
│       └── Lamp1, Lamp2, Lamp3 (OmniLight3D)
├── Antboy (antboy.tscn instance)
├── Navigation (Node · world_navigation.gd)
├── GPSBeacon (Label3D)
├── HUD (antboy_hud.tscn instance)
└── WorldMapHUD (world_map_hud.tscn · CanvasLayer)
    └── Root (Control · world_map_hud.gd)
        └── Safe (Control)
            ├── RadarCard (PanelContainer)
            │   └── Stack (VBoxContainer)
            │       ├── Clock (Label)
            │       ├── RadarMask (Control)
            │       │   └── Radar (Control · world_map_canvas.gd)
            │       └── RadarKey (Label)
            ├── Full (ColorRect)
            │   └── Frame (VBoxContainer)
            │       ├── Top (HBoxContainer)
            │       │   └── Title, Layer, ZoomOut, ZoomIn, Center, Close
            │       ├── Body (HBoxContainer)
            │       │   ├── MapMask (Control)
            │       │   │   └── Map (Control · world_map_canvas.gd)
            │       │   └── Sidebar (PanelContainer)
            │       │       └── Actions (VBoxContainer)
            │       │           └── Destination, Route, Discovery, Travel, Clear,
            │       │               Beacon, Spacer, WeatherTitle, Weather, Time
            │       └── Hint (Label)
            └── Loading (ColorRect)
                └── LoadingStatus (Label)
~~~

A detail sector contains a Geometry GLB instance and a Collision node holding the authored climbable and ordinary static shapes. Large structures also carry box occluders. Trees, grass, lamp poles, and lamp lenses are grouped into separate MultiMeshes at runtime. Colony detail sectors add local lamps. Civic Plaza adds throwable props, destructible targets, and the parked coupe. Each matching proxy scene holds a single simplified GLB without gameplay nodes. [Detail sector example](../src/world/chunks/free_roam/sector_2_2.tscn) · [Proxy sector example](../src/world/chunks/free_roam/sector_2_2_proxy.tscn)

## Runtime contracts

| System | Behavior |
| --- | --- |
| Streaming | The current sector uses detail. Nearby sectors prefetch detail within 46 m of a shared edge and keep it until Antboy moves 54 m away from that edge. The streamer limits background work to two active requests and one scene install per frame. It holds the outgoing representation until its replacement is ready. The shared surface foundation keeps walkable ground in place during swaps. |
| Minimap and map | The HUD draws the authored 2D atlas and CanvasItem overlays. The radar follows Antboy's horizontal heading. Both views use the same waypoint and route data. |
| GPS | AStar3D chooses the shortest connected road route between projected endpoints. The graph includes intersections, the side streets in Downtown, and the colony ramps. The route refreshes after 12 m of travel or a change of level. Its first and last sections connect the road to the player or the custom waypoint. |
| Map markers | Attach [WorldMapMarker](../src/ui/world_map/world_map_marker.gd) to an actor or mission point and choose Mission, Enemy, Tank, Helicopter, or Police. The map reads the marker's live position and level. Mission and faction spawning are Phase 5. |
| Discoveries | PlayerProfile schema 3 adds **unlocked_travel_points**. Existing profiles load with their previous values and an empty list for this new field. Fast travel locks movement and retains the loaded departure sector until the destination is ready. A failed transfer restores control at the departure point when that sector is available. Destroyed street props stay destroyed for the current free-roam session when their sectors are streamed again. |
| Day and weather | The default day takes eight real-time minutes. The procedural sky, sun, moon, and ambient lighting transition with the clock. Streetlamp lenses and parked headlights activate at night. Three nearby lamp lights illuminate the player area. Rain uses a bounded particle emitter and switches off underground. |

The implementation uses Godot's threaded loader, graph routing, native MultiMesh, and a sky shader with a throttled uniform update. [Threaded loading](https://docs.godotengine.org/en/4.4/tutorials/io/background_loading.html) · [AStar3D](https://docs.godotengine.org/en/4.4/classes/class_astar3d.html) · [MultiMesh](https://docs.godotengine.org/en/4.4/classes/class_multimesh.html) · [Sky shaders](https://docs.godotengine.org/en/4.4/tutorials/shaders/shader_reference/sky_shader.html)

## Original GLB source and pivots

Run the exporter from the project directory. It regenerates the 50 sector GLBs, four shared prop GLBs, the exact sector scenes, the collision foundation, both PNG atlases, and the layout resource. Generation is deterministic. [Blender source](../tools/build_open_world.py)

~~~sh
blender --background --factory-startup --python-exit-code 1 --python tools/build_open_world.py
~~~

| Asset | Origin and setup |
| --- | --- |
| Sector detail and proxy | Local origin at the minimum X/Z corner of the sector, ground at Y=0. The streamer places each root at the sector coordinate × 256 m. Detail and proxy share the same origin and terrain edges. |
| park_tree.glb and park_grass.glb | Origin at ground contact with local +Y up. Instance layout stores location and scale. |
| streetlamp.glb | Origin at the pole base. The pole and lens are separate meshes. The arm points along local −Z and can rotate around Y. |
| travel_pad.glb | Origin at the center of the pad base. The circular collision shape is made by the world scene. |
| Parked coupe and breakable crates | Reuse the original GLBs from the earlier phases. The parked coupe adds a night-controlled Headlights rig. The breakable crate uses the reusable AntboyTarget hit receiver. |

Target-device performance and mobile gesture testing remain to be measured. The phase includes the desktop-rendered inspection-to-world flow and simulated touch testing.

## Streaming regression check

Run the scene below after importing the project. It checks for detail prefetch at a sector boundary, holds the same scene when Antboy backs up across the preload line, verifies the eventual proxy swap, and forces a destination-load failure to check that Antboy can resume at the departure point. The fixture seeds its own travel unlocks for the test session. [Regression scene](../tests/phase_3_streaming.tscn)

~~~sh
godot --headless --path . --fixed-fps 60 res://tests/phase_3_streaming.tscn
~~~
