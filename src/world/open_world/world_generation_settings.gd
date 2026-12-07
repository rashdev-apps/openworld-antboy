class_name WorldGenerationSettings
extends Resource

## Rebuild the outer sectors with tools/build_open_world.py -- --new-sectors
## after editing the layout settings.
@export_group("Generated Layout")
@export var seed: int = 2719
@export_range(3, 6, 1) var westward_columns: int = 3
@export_range(1, 3, 1) var boundary_rows: int = 1
@export_range(5, 9, 1) var outer_region_count: int = 9
@export_range(0.35, 1.0, 0.05) var building_density: float = 0.92
@export_range(0.3, 1.5, 0.05) var tree_density: float = 1.0
@export_range(8.0, 16.0, 0.5) var road_width: float = 12.0
@export_range(0.5, 1.6, 0.1) var terrain_elevation: float = 1.0
@export_range(0.0, 1.0, 0.05) var shortcut_frequency: float = 0.85
@export var vegetation_seed_offset: int = 137

@export_group("Runtime")
@export_range(0, 3, 1) var ambient_npcs_per_chunk: int = 2
@export_range(45.0, 130.0, 5.0) var object_spawn_distance: float = 80.0
@export_range(35.0, 75.0, 5.0) var detail_prefetch_distance: float = 46.0
@export_range(1, 3, 1) var desktop_proxy_radius: int = 2
@export_range(1, 2, 1) var mobile_proxy_radius: int = 1
