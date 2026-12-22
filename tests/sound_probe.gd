extends Node3D
## Drops the same knock at different places around the camera and checks what arrives: level, delay, brightness, side.
## Run with: --audio-driver Dummy res://tests/sound_probe.tscn
func _ready() -> void:
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	seed(5)
	for b: String in ["Master", "Marbles"]:
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index(b), 0.0)
	var cap := AudioEffectCapture.new()
	cap.buffer_length = 4.0
	AudioServer.add_bus_effect(0, cap)
	await get_tree().create_timer(0.5).timeout
	var rows := []
	for d: Vector3 in [Vector3(0, 0, -6), Vector3(0, 0, -20), Vector3(0, 0, -60), Vector3(0, 0, -150), Vector3(-12, 0, -4), Vector3(12, 0, -4)]:
		cap.clear_buffer()
		Sfx._send(Sfx._stream("knock2"), d, 0.0, 1.0, 4000.0)
		await get_tree().create_timer(1.3).timeout
		rows.append(_measure(cap.get_buffer(cap.get_frames_available())))
		print("RESULT %5.0f m  level %6.1f dB  arrives %4.0f ms  top end %6.1f dB  left-right %+5.1f dB" % [d.length(), rows[-1][0], rows[-1][1], rows[-1][2], rows[-1][3]])
	var ok: bool = rows[0][0] > rows[1][0] + 4.0 and rows[1][0] > rows[2][0] + 4.0 and rows[2][0] > rows[3][0] + 3.0
	ok = ok and rows[0][2] > rows[2][2] + 2.0 and rows[0][2] > rows[3][2] + 4.0 and rows[3][1] > rows[0][1] + 250.0 and rows[4][3] > 3.0 and rows[5][3] < -3.0
	print("RESULT sound %s" % ("OK" if ok else "BAD"))
	get_tree().quit(0 if ok else 1)

func _measure(b: PackedVector2Array) -> Array:
	var sr := AudioServer.get_mix_rate()
	var peak := 0.0
	var l := 0.0
	var r := 0.0
	var all := 0.0
	var high := 0.0
	var lp := 0.0
	var k := 1.0 - exp(-TAU * 1000.0 / sr)
	for v in b:
		var m := (v.x + v.y) * 0.5
		peak = maxf(peak, absf(m))
		l += v.x * v.x
		r += v.y * v.y
		lp += (m - lp) * k
		all += m * m
		high += (m - lp) * (m - lp)
	var first := 0
	for i in b.size():
		if absf(b[i].x + b[i].y) * 0.5 > peak * 0.2:
			first = i
			break
	return [10.0 * log(all + 1e-12) / log(10.0), first * 1000.0 / sr, 10.0 * log((high + 1e-12) / (all + 1e-12)) / log(10.0), 10.0 * log((l + 1e-12) / (r + 1e-12)) / log(10.0)]
