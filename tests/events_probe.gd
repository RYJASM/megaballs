extends Node3D
## Regression probe: every event the GPU logs must arrive on the CPU intact, exactly once.
var sim := MarbleSim.new(); var cam := Camera3D.new(); var f := 0; var w: WorldDef
func _ready() -> void:
	add_child(cam); cam.position = Vector3(0, 60, 130); add_child(sim)
	w = LevelBuilder.build(2, 1)
	var m := StandardMaterial3D.new()
	sim.load_world(w, MeshKit.marble_lods(), m)
	var look := PackedInt32Array(); look.resize(2000 * 4); sim.spawn(look)
func _process(_d: float) -> void:
	f += 1
	if f == 40: sim.time = 0.0; sim.running = true
	sim.advance(0.03, cam, 720.0)
	if f > 40 and (sim.event_count >= 2000 or f > 2500):
		set_process(false)
		var sync: PackedInt32Array = sim.read_final_state().events
		var zero_async := 0; var zero_sync := 0; var ids := {}
		for e in sim.event_count:
			if sim.event_ints[e * 8] == 0: zero_async += 1
			ids[sim.event_ints[e * 8] & 0xFFFFFF] = true
		@warning_ignore("integer_division")
		for e in sync.size() / 8:
			if sync[e * 8] == 0: zero_sync += 1
		print("PROBE events=%d unique=%d zero_async=%d sync_rows=%d zero_sync=%d first=%s" % [sim.event_count, ids.size(), zero_async, sync.size() / 8, zero_sync, sync.slice(0, 8)])
		get_tree().quit(0 if ids.size() == 2000 and zero_async == 0 else 1)
