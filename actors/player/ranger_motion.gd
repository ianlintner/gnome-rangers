class_name RangerMotion
extends RefCounted
## Cut the in-place, playable actions out of the ranger's longer, multi-action takes.
## Times in the source tables are GLB seconds, NOT gameplay timings. Keep the originals
## intact: only this instance's AnimationTree uses the derived library.

# Source poses: coil, start of cut, reach, follow-through. Second hit uses the return
# cut, not another right-to-left swing. Third is the first thrust, before the extra slash.
const CUTS: Dictionary = {
	&"attack_light_1": Vector4(0.48, 0.68, 0.77, 0.90),
	&"attack_light_2": Vector4(0.74, 0.82, 0.94, 1.11),
	&"attack_light_3": Vector4(0.47, 0.70, 0.87, 1.14),
	&"attack_heavy": Vector4(0.02, 0.35, 0.54, 0.79),
}
# Sword yaw/elevation in model space at those same poses, in degrees.
const ARC: Dictionary = {
	&"attack_light_1": [Vector2(-115, 40), Vector2(-62, 14), Vector2(0, 5), Vector2(89, -8)],
	&"attack_light_2": [Vector2(103, 29), Vector2(67, 20), Vector2(0, -10), Vector2(-88, -22)],
	&"attack_light_3": [Vector2(-72, 48), Vector2(-43, 35), Vector2(-16, 18), Vector2(29, 0)],
	&"attack_heavy": [Vector2(-127, 67), Vector2(-73, 36), Vector2(0, 6), Vector2(114, -15)],
}
const GUARD := Vector2(-37, 31)

var _charge_seconds: float
var _follow: Animation
var _player: AnimationPlayer
var _idle: Animation
var _library := AnimationLibrary.new()


func install(
	player: AnimationPlayer, stats: CharacterStats, moves: MeleeMoveset, bow: BowData
) -> void:
	_player = player
	_idle = player.get_animation(&"idle")
	# Walk is three cycles. The shorter, faster gnome needs a higher cadence than
	# the source walk/run. The body, never the rig, supplies horizontal travel.
	for gait: StringName in [&"walk", &"run", &"sprint"]:
		var source: Animation = player.get_animation(gait)
		var duration: float = {&"walk": 1.68, &"run": 0.41, &"sprint": 0.30}[gait]
		var loop := _cut(gait, [Vector2.ZERO, Vector2(duration, source.length)])
		loop.loop_mode = Animation.LOOP_LINEAR
		_library.add_animation(gait, loop)
	var roll: float = stats.dodge_duration
	var dodge := _cut(
		&"dodge_roll",
		[
			Vector2(0, 0.1),
			Vector2(roll * 0.34, 0.83),
			Vector2(roll, 1.47),
			Vector2(roll + stats.dodge_recovery, 1.83)
		]
	)
	_library.add_animation(&"dodge_roll", dodge)
	# A neutral dodge is a backstep. Use the crouch and return instead of
	# interrupting the forward somersault with the ranger still upside down.
	var back := stats.backstep_duration
	var retreat := _cut(
		&"dodge_roll",
		[
			Vector2(0, -1),
			Vector2(back * 0.46, 0.49),
			Vector2(back, 0.35),
			Vector2(back + stats.dodge_recovery, -1)
		]
	)
	_library.add_animation(&"backstep", retreat)
	if moves != null:
		for attack: AttackData in moves.light_chain:
			_attack(attack)
		_attack(moves.heavy)
	if bow != null and player.has_animation(&"bow_draw"):
		_archery(bow)
	player.add_animation_library(&"ranger", _library)


func _attack(attack: AttackData) -> void:
	if (
		attack == null
		or not CUTS.has(attack.animation_name)
		or not _player.has_animation(attack.animation_name)
	):
		return
	var key: StringName = attack.animation_name
	var take: Vector4 = CUTS[key]
	var arc: Array = ARC[key]
	var heavy: bool = key == &"attack_heavy"
	if heavy:
		_charge_seconds = attack.charge_time_max
		var hold := _cut(key, [Vector2(0, -1), Vector2(0.22, take.x)])
		_sword(hold, [0.0, hold.length], [GUARD, arc[0]])
		_library.add_animation(&"charge", hold)
	var start: float = attack.windup
	var contact: float = start + attack.active * 0.40
	var end: float = start + attack.active
	var length: float = attack.total_duration()
	var coil: float = start * 0.62
	var swing := _cut(
		key,
		[
			Vector2(0, take.x if heavy else -1),
			Vector2(coil, take.x),
			Vector2(start, take.y),
			Vector2(contact, take.z),
			Vector2(end, take.w),
			Vector2(length, -1)
		]
	)
	_sword(
		swing,
		[0.0, coil, start, contact, end, length],
		[arc[0] if heavy else GUARD, arc[0], arc[1], arc[2], arc[3], GUARD]
	)
	_library.add_animation(key, swing)


func _sword(clip: Animation, times: Array, angles: Array) -> void:
	var track := clip.add_track(Animation.TYPE_ROTATION_3D)
	clip.track_set_path(track, ^"RangerGear/Sword")
	for i: int in times.size():
		clip.rotation_track_insert_key(track, times[i], blade_rotation(angles[i]))


static func blade_rotation(angle: Vector2) -> Quaternion:
	return (
		Quaternion(Vector3.UP, deg_to_rad(angle.x))
		* Quaternion(Vector3.RIGHT, deg_to_rad(-angle.y))
	)


## Both clips are cut from the same take, with the same track layout (blade
## included). Only change the first key on this ranger's private swing.
func prepare_swing(charge: float) -> void:
	if not _library.has_animation(&"charge"):
		return
	var hold := _library.get_animation(&"charge")
	var swing := _library.get_animation(&"attack_heavy")
	var time := minf(charge * _charge_seconds, hold.length)
	for track: int in swing.get_track_count():
		if hold.track_get_type(track) == Animation.TYPE_POSITION_3D:
			swing.track_set_key_value(track, 0, hold.position_track_interpolate(track, time))
		else:
			swing.track_set_key_value(track, 0, hold.rotation_track_interpolate(track, time))


func _archery(bow: BowData) -> void:
	# Don't let the long look-around in idle turn the bow away from the target.
	_library.add_animation(&"stance", _cut(&"idle", [Vector2(0, 1.05), Vector2(1, 1.05)]))
	var draw: float = bow.draw_time_full
	var loose: float = bow.nock_time
	var nock := 2.05
	_library.add_animation(&"bow_aim", _cut(&"bow_draw", [Vector2(0, nock), Vector2(loose, nock)]))
	_library.add_animation(
		&"bow_draw",
		_cut(&"bow_draw", [Vector2(0, nock), Vector2(draw * 0.35, 2.40), Vector2(draw, 3.25)])
	)
	# Recoil, return to the nock, then settle just before the next draw.
	_follow = _cut(&"bow_draw", [Vector2(0, 4.35), Vector2(loose, nock)])
	_library.add_animation(
		&"bow_release",
		_cut(
			&"bow_draw",
			[
				Vector2(0, 3.25),
				Vector2(loose * 0.20, 3.25),
				Vector2(loose * 0.40, nock),
				Vector2(loose * 0.90, nock)
			]
		)
	)


## Transfer the take's follow-through relative to the pose actually drawn.
## A quick shot recoils without first yanking the string back to the cheek.
func prepare_release(ratio: float) -> void:
	var draw := _library.get_animation(&"bow_draw")
	var release := _library.get_animation(&"bow_release")
	for track: int in draw.get_track_count():
		if draw.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var held := draw.rotation_track_interpolate(track, ratio * draw.length)
		var full := draw.rotation_track_interpolate(track, draw.length)
		var recoil := full.inverse() * _follow.rotation_track_interpolate(track, 0.0)
		release.track_set_key_value(track, 0, held)
		release.track_set_key_value(
			track, 1, held * Quaternion.IDENTITY.slerp(recoil, lerpf(0.45, 0.78, ratio))
		)


## Each marker pairs destination seconds with a source pose (-1 = idle).
## Sample continuous portions at the take's native 30 fps. At either end of an
## attack, let Godot interpolate directly between guard and the authored pose.
func _samples(markers: Array[Vector2]) -> Array[Vector2]:
	var keys: Array[Vector2] = [markers[0]]
	for index: int in range(1, markers.size()):
		var a: Vector2 = markers[index - 1]
		var b: Vector2 = markers[index]
		if a.y >= 0 and b.y > a.y:
			var steps := ceili((b.y - a.y) * 30.0)
			for i: int in range(1, steps):
				keys.append(a.lerp(b, float(i) / steps))
		keys.append(b)
	return keys


func _cut(key: StringName, markers: Array[Vector2]) -> Animation:
	var source: Animation = _player.get_animation(key)
	var clip := Animation.new()
	clip.length = markers[-1].x
	var keys := _samples(markers)
	for track: int in source.get_track_count():
		var kind := source.track_get_type(track)
		if kind not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D]:
			continue
		var path := source.track_get_path(track)
		var dest := clip.add_track(kind)
		clip.track_set_path(dest, path)
		var idle_track := _idle.find_track(path, kind)
		for point: Vector2 in keys:
			var idle: bool = point.y < 0 and idle_track >= 0
			var take: Animation = _idle if idle else source
			var tr: int = idle_track if idle else track
			var time := maxf(point.y, 0.0)
			if kind == Animation.TYPE_POSITION_3D:
				var hips := take.position_track_interpolate(tr, time)
				if not idle and key in [&"sprint", &"dodge_roll", &"attack_light_3"]:
					var anchor := _idle.position_track_interpolate(idle_track, 0.0)
					hips.x = anchor.x
					hips.z = anchor.z
				clip.position_track_insert_key(dest, point.x, hips)
			else:
				var pose := take.rotation_track_interpolate(tr, time)
				if key == &"bow_draw" and path.get_subname(0) == &"Spine":
					# The archer faces +X. Bring the upper half around to model +Z.
					var pelvis := source.find_track(^"%GeneralSkeleton:Hips", kind)
					pose = (
						Quaternion(Vector3.UP, -PI * 0.5)
						* source.rotation_track_interpolate(pelvis, time)
						* pose
					)
				clip.rotation_track_insert_key(dest, point.x, pose)
	return clip
