class_name Grukk
extends BossBase
## Grukk the Ironjaw: the first boss. All numbers and move choices live in `.tres`;
## this script binds Grukk's skeletal animation playback, roar stagger and death VFX.

const BLEND_LOCOMOTION: float = 0.14
const BLEND_ACTION: float = 0.08
const WALK_ANIM_SPEED: float = 1.75
const STRAFE_ANIM_SPEED: float = 1.25
const RUN_ANIM_SPEED: float = 0.85

@export_range(0.0, 20.0, 0.1) var roar_radius: float = 7.0
@export_range(0.0, 200.0, 1.0) var roar_poise_damage: float = 40.0
@export var roar_vfx_path: String = ""
@export var death_vfx_path: String = ""

var _has_idle: bool = false
var _has_walk: bool = false
var _has_run: bool = false
var _has_strafe_left: bool = false
var _has_strafe_right: bool = false
var _has_stagger: bool = false
var _active_clip: StringName = &""
var _active_rate: float = -1.0
var _last_strafe_clip: StringName = &"strafe_left"

@onready var _glb: Node3D = $Model/GrukkGlb


func _ready() -> void:
	roar_started.connect(_on_roar_started)
	super._ready()
	GrukkAnimator.install(animation_player, _glb)
	_cache_clip_flags()
	_vfx_scene(roar_vfx_path)
	_vfx_scene(death_vfx_path)
	# After the base class, so the defeat is already latched and announced.
	health.died.connect(_spawn_death_vfx)
	poise.poise_broken.connect(_on_poise_broken)
	_loop_animation(&"idle", 1.0)


func reset_boss() -> void:
	super.reset_boss()
	# A death after victory does not start another run. Leave the fall untouched.
	if defeated:
		return
	_active_clip = &""
	_active_rate = -1.0
	_loop_animation(&"idle", 1.0)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if runner.is_busy():
		_active_clip = &""
		_active_rate = -1.0
		return
	match state_machine.current_state_name:
		&"Idle":
			_loop_animation(&"idle", 1.0)
		&"Approach":
			# The navigation detour around cover stays in Approach.
			var step := global_basis.transposed() * get_real_velocity()
			if absf(step.x) > maxf(0.05, absf(step.z)):
				_loop_animation(_pick_strafe_clip(step.x), STRAFE_ANIM_SPEED * speed_multiplier)
			elif phase_controller.phase >= 2 and _has_run:
				_loop_animation(&"run", RUN_ANIM_SPEED)
			else:
				_loop_animation(&"walk", WALK_ANIM_SPEED * speed_multiplier)
		&"Strafe":
			var side := global_basis.x.dot(get_real_velocity())
			_loop_animation(_pick_strafe_clip(side), STRAFE_ANIM_SPEED * speed_multiplier)
		&"Staggered":
			if _active_clip != &"stagger":
				_play_animation(&"stagger")
		_:
			_active_clip = &""
			_active_rate = -1.0


func _cache_clip_flags() -> void:
	if animation_player == null:
		return
	_has_idle = animation_player.has_animation(&"idle")
	_has_walk = animation_player.has_animation(&"walk")
	_has_run = animation_player.has_animation(&"run")
	_has_strafe_left = animation_player.has_animation(&"strafe_left")
	_has_strafe_right = animation_player.has_animation(&"strafe_right")
	_has_stagger = animation_player.has_animation(&"stagger")


func _has_cached_clip(clip: StringName) -> bool:
	var ok: bool = false
	match clip:
		&"idle":
			ok = _has_idle
		&"walk":
			ok = _has_walk
		&"run":
			ok = _has_run
		&"strafe_left":
			ok = _has_strafe_left
		&"strafe_right":
			ok = _has_strafe_right
		&"stagger":
			ok = _has_stagger
		_:
			ok = animation_player != null and animation_player.has_animation(clip)
	return ok


func _pick_strafe_clip(lateral: float) -> StringName:
	if lateral < -0.05 and _has_strafe_left:
		_last_strafe_clip = &"strafe_left"
	elif lateral > 0.05 and _has_strafe_right:
		_last_strafe_clip = &"strafe_right"
	if _has_cached_clip(_last_strafe_clip):
		return _last_strafe_clip
	return &"walk"


func _play_animation(clip: StringName) -> void:
	if animation_player == null or clip == &"" or not _has_cached_clip(clip):
		return
	if not is_equal_approx(_active_rate, 1.0):
		animation_player.speed_scale = 1.0
		_active_rate = 1.0
	# Replacing an attack or entering phase two can request the same one-shot
	# while the locomotion cache is suspended. Restart with the new timer.
	if animation_player.current_animation == clip:
		animation_player.stop()
	animation_player.play(clip, BLEND_ACTION)
	_active_clip = clip


func _loop_animation(clip: StringName, rate: float) -> void:
	if animation_player == null or not _has_cached_clip(clip):
		return
	if not is_equal_approx(_active_rate, rate):
		animation_player.speed_scale = rate
		_active_rate = rate
	if _active_clip != clip:
		animation_player.play(clip, BLEND_LOCOMOTION)
		_active_clip = clip


func _on_poise_broken() -> void:
	if state_machine.current_state_name == &"Staggered":
		_play_animation(&"stagger")


func _on_roar_started() -> void:
	var wave: Node = _make_vfx(roar_vfx_path)
	if wave != null:
		add_child(wave)
	if target == null:
		return
	var delta: Vector3 = target.global_position - global_position
	delta.y = 0.0
	if delta.length() > roar_radius:
		return
	var player_poise: PoiseComponent = target.get_node_or_null("Poise") as PoiseComponent
	if player_poise != null:
		player_poise.take_poise_damage(roar_poise_damage)


## Parented beside Grukk, not to him, so the burst finishes on its own.
func _spawn_death_vfx() -> void:
	if get_parent() == null:
		return
	var burst := _make_vfx(death_vfx_path) as Node3D
	if burst == null:
		return
	get_parent().add_child(burst)
	burst.global_position = global_position


func _make_vfx(path: String) -> Node:
	var packed: PackedScene = _vfx_scene(path)
	return packed.instantiate() if packed != null else null
