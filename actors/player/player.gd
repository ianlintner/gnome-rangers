class_name Player
extends CharacterBody3D
## The playable gnome ranger: a CharacterBody3D that assembles components and a
## node state machine. States call the movement helpers here; this script owns no
## behaviour of its own beyond wiring and animation parameters.
##
## Facing convention: the body's forward is -Z (Godot default). Put the visual under
## `PlayerModel`; a GLB that faces +Z is rotated by PI on that node, never here.

## Scene-tree group the player joins (the mount and the flow controller look it up).
const GROUP: StringName = &"player"

## Player state name -> animation-tree node; every other state plays `Locomotion`.
const ANIM_NODES: Dictionary = {
	&"Dodge": &"Dodge",
	&"Mounting": &"Ride",
	&"Mounted": &"Ride",
	&"MountedSprint": &"Ride",
	&"MountedAim": &"Ride",
	&"Dismounting": &"Ride",
	&"KnockedOff": &"KnockedOff",
	&"Aim": &"BowDraw",
	&"AttackHeavy": &"HeavyCharge",
	&"Stagger": &"HitReact",
	&"Dead": &"Death",
}

## Stats used by every state; tuned in `player_stats.tres`.
@export var stats: CharacterStats
## Optional camera rig that defines "camera-relative". Falls back to the body's facing.
@export var camera_path: NodePath
## Health and poise numbers; tuned in `player_combat_stats.tres`.
@export var combat_stats: CombatStats
## Light chain, heavy and input buffer; tuned in `player_moveset.tres`.
@export var moveset: MeleeMoveset
## Visual-only lift of the model while mounted, so the gnome's hips rest on the saddle
## (the seat origin is tuned for the old capsule). Collision and hit timing are untouched.
@export var mounted_model_offset: Vector3 = Vector3(0.0, 0.5, 0.0)

## The camera rig movement is relative to, or null.
var camera: ThirdPersonCamera = null
## The cat being ridden, or null on foot.
var mount: CatMount = null
## Direction (world, horizontal) a knock-off throws the rider; set before `KnockedOff`.
var knock_off_direction: Vector3 = Vector3.ZERO

var _model_rest_position: Vector3 = Vector3.ZERO
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var _saved_collision_layer: int = 0
var _saved_collision_mask: int = 0
var _restore_on_revive := false
var _interaction_target: Interactable = null

@onready var stamina: StaminaComponent = $Stamina
@onready var health: HealthComponent = $Health
@onready var poise: PoiseComponent = $Poise
@onready var flask: FlaskComponent = $Flask
@onready var melee: AttackRunner = $AttackRunner
@onready var bow: BowComponent = $Bow
@onready var hurtbox: HurtboxComponent = $Hurtbox
@onready var state_machine: StateMachine = $StateMachine
@onready var lock_selector: LockOnSelector = $LockOnSelector
@onready var model: Node3D = $PlayerModel
@onready var animator: PlayerAnimator = $PlayerAnimator


func _ready() -> void:
	add_to_group(GROUP)
	if stats == null:
		stats = CharacterStats.new()
	if not camera_path.is_empty():
		camera = get_node_or_null(camera_path) as ThirdPersonCamera
	if combat_stats == null:
		combat_stats = CombatStats.new()
	if moveset == null:
		moveset = MeleeMoveset.new()
	stamina.apply_stats(stats)
	stamina.changed.connect(_on_stamina_changed)
	health.apply_stats(combat_stats)
	poise.apply_stats(combat_stats)
	health.changed.connect(_on_health_changed)
	health.died.connect(_on_died)
	poise.poise_broken.connect(stagger)
	hurtbox.damaged.connect(_on_damaged)
	melee.animation_requested.connect(_on_attack_animation)
	bow.draw_changed.connect(_on_draw_changed)
	bow.fired.connect(_on_bow_fired)
	animator.setup(model, stats, moveset, bow.data)
	state_machine.state_changed.connect(_on_state_changed)
	state_machine.transition_to(&"Idle")
	EventBus.player_respawned.connect(revive)
	EventBus.player_flask_changed.emit(flask.charges, FlaskComponent.MAX_CHARGES)


## Brings a dead player back to the idle state. Health/stamina pools are refilled
## by the flow controller before it emits `player_respawned`; this only restarts
## the state machine, which otherwise has no exit from Dead.
func revive() -> void:
	if _restore_on_revive:
		# Main has now moved us to the checkpoint, clear of the fatal contact.
		_restore_on_revive = false
		_restore_foot_collision()
	if state_machine.current_state_name == &"Dead":
		state_machine.transition_to(&"Idle")


func _exit_tree() -> void:
	if EventBus.player_respawned.is_connected(revive):
		EventBus.player_respawned.disconnect(revive)


func _physics_process(_delta: float) -> void:
	_update_locomotion_blend()
	_publish_interaction_target()


## Announces the nearest interactable on change. The HUD listens for this instead
## of polling the world, so a rest prompt appears just by walking into a ring.
func _publish_interaction_target() -> void:
	var target: Interactable = find_interactable()
	if target == _interaction_target:
		return
	_interaction_target = target
	EventBus.interaction_target_changed.emit(target)


## Raw movement input; x is right, y is back (Godot's get_vector convention).
func get_move_input() -> Vector2:
	return Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")


## True when the raw input is past the deadzone.
func has_move_input() -> bool:
	return get_move_input().length() > stats.input_deadzone


## Horizontal world direction of the movement input, camera-relative, length <= 1.
func get_move_direction() -> Vector3:
	var input: Vector2 = get_move_input()
	if input.length() <= stats.input_deadzone:
		return Vector3.ZERO
	var basis: Basis = get_view_basis()
	return (basis.x * input.x + basis.z * input.y).limit_length(1.0)


## Flat yaw basis of the camera (or of the body when no camera is assigned).
func get_view_basis() -> Basis:
	if camera != null:
		return camera.get_flat_basis()
	return Basis(Vector3.UP, rotation.y)


## Horizontal forward of the view, used by the lock-on cone.
func get_view_forward() -> Vector3:
	return -get_view_basis().z


## Horizontal direction the body currently faces.
func get_facing() -> Vector3:
	return Vector3(-global_basis.z.x, 0.0, -global_basis.z.z).normalized()


## Moves horizontally towards `desired` (world velocity) with `accel`, applies gravity
## and calls move_and_slide. Every state ends its physics_update through this.
func locomote(desired: Vector3, accel: float, delta: float) -> void:
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	horizontal = horizontal.move_toward(Vector3(desired.x, 0.0, desired.z), accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if is_on_floor() and velocity.y <= 0.0:
		velocity.y = 0.0
	else:
		velocity.y -= _gravity * delta
	move_and_slide()


## Turns the body to face `direction` at the stats turn rate. Zero is ignored.
func face_direction(direction: Vector3, delta: float) -> void:
	if direction.length_squared() < 0.0001:
		return
	var target_yaw: float = atan2(-direction.x, -direction.z)
	rotation.y = rotate_toward(rotation.y, target_yaw, stats.turn_rate * delta)


## Snaps the body to face `direction` immediately (dodge start).
func snap_facing(direction: Vector3) -> void:
	if direction.length_squared() > 0.0001:
		rotation.y = atan2(-direction.x, -direction.z)


## Facing step shared by walking states: strafe at the lock-on target while locked,
## otherwise turn towards `move_direction`.
func update_facing(move_direction: Vector3, delta: float, allow_strafe: bool = true) -> void:
	var target: Node3D = lock_selector.current_target
	if allow_strafe and target != null:
		var to_target: Vector3 = target.global_position - global_position
		to_target.y = 0.0
		face_direction(to_target, delta)
	else:
		face_direction(move_direction, delta)


## Refills health, stamina and poise; used by checkpoint rests and respawns.
func restore_vitals() -> void:
	health.reset()
	stamina.reset()
	poise.reset()
	flask.cancel_sip()
	EventBus.player_flask_changed.emit(flask.charges, FlaskComponent.MAX_CHARGES)


## The enabled [Interactable] (checkpoint, ...) whose area the player stands in, or null.
func find_interactable() -> Interactable:
	var query := PhysicsPointQueryParameters3D.new()
	query.position = global_position + Vector3.UP * stats.lock_eye_height
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.collision_mask = Interactable.LAYER
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_point(query):
		var interactable := hit.get("collider") as Interactable
		if interactable != null and interactable.enabled:
			return interactable
	return null


## Puts the player in the Stagger state; called on poise break. A dead player stays dead.
func stagger() -> void:
	if health.is_dead():
		return
	if mount != null:
		knock_off(-get_facing())  # a poise break in the saddle throws the rider
		return
	state_machine.transition_to(&"Stagger")


## The cat to ride or call: the nearest node in the `mount` group, or null.
func find_mount() -> CatMount:
	if mount != null:
		return mount
	var best: CatMount = null
	var best_distance: float = INF
	for node: Node in get_tree().get_nodes_in_group(CatMount.GROUP):
		var cat := node as CatMount
		if cat != null:
			var distance: float = cat.global_position.distance_to(global_position)
			if distance < best_distance:
				best = cat
				best_distance = distance
	return best


## Starts riding `cat`: the body stops colliding (the cat carries it) and the Mounting
## state blends it onto the saddle. Called by [method CatMount.attach_rider].
func begin_ride(cat: CatMount) -> void:
	mount = cat
	_model_rest_position = model.position
	model.position = _model_rest_position + mounted_model_offset
	_saved_collision_layer = collision_layer
	_saved_collision_mask = collision_mask
	collision_layer = 0
	collision_mask = 0
	velocity = Vector3.ZERO
	state_machine.transition_to(&"Mounting")


## Leaves the saddle: collisions return. The caller (dismount or knock-off state) picks
## the next state. Called by [method CatMount.detach_rider].
func end_ride() -> void:
	if mount != null:
		model.position = _model_rest_position
	mount = null
	if health.is_dead():
		_restore_on_revive = true
	else:
		_restore_foot_collision()


## Boarding checks the same layers that the ranger will meet after release.
func on_foot_mask() -> int:
	return _saved_collision_mask if mount != null else collision_mask


func _restore_foot_collision() -> void:
	collision_layer = _saved_collision_layer
	collision_mask = _saved_collision_mask


## Throws the rider off the cat along `direction` into the KnockedOff stagger.
## Ignored on foot and for a dead player.
func knock_off(direction: Vector3) -> void:
	if mount == null or health.is_dead():
		return
	knock_off_direction = direction
	state_machine.transition_to(&"KnockedOff")


## Fires the drawn arrow from the chest along the camera's aim. Returns the arrow, or
## null when not drawing or stamina refuses.
func fire_bow() -> Arrow:
	var origin: Vector3 = global_position + Vector3.UP * bow.data.muzzle_height
	var view: Camera3D = camera.camera if camera != null else null
	var exclude: Array[RID] = [hurtbox.get_rid()]
	var direction: Vector3 = bow.aim_direction(self, origin, view, exclude)
	return bow.fire(self, origin, direction, stamina)


func _update_locomotion_blend() -> void:
	animator.set_velocity(global_basis.inverse() * Vector3(velocity.x, 0.0, velocity.z))


func _on_state_changed(_from_name: StringName, to_name: StringName) -> void:
	# A poise break or a throw can interrupt without costing any health.
	if to_name in [&"Stagger", &"KnockedOff", &"Dead"]:
		flask.cancel_sip()
	if to_name == &"AttackLight":
		return  # the attack runner requests the attack clip itself
	# Dismounting.enter() can release us or be refused by a moving blocker.
	# Only keep the seated pose while attached, never at floor height.
	if to_name == &"Dismounting" and mount == null:
		animator.play_for_state(PlayerAnimator.LOCOMOTION)
		return
	if to_name in [&"Aim", &"MountedAim"]:
		# begin_draw() runs on entry and emits only on success. A refused draw
		# waits at the nock pose; the eventual signal starts the real draw.
		if not bow.drawing:
			animator.play_bow(&"BowAim", to_name == &"MountedAim")
		return
	if to_name == &"Dodge" and get_move_direction().is_zero_approx():
		animator.play_for_state(&"Backstep")
	else:
		# Let a fired shot settle through a brief aim-button release, but
		# never defer an interrupt, dismount or other action.
		var finish_shot := to_name in [&"Idle", &"Move", &"Mounted"]
		animator.play_for_state(ANIM_NODES.get(to_name, PlayerAnimator.LOCOMOTION), finish_shot)


func _on_attack_animation(animation_name: StringName) -> void:
	animator.play_clip(animation_name, melee.charge_ratio)


func _on_stamina_changed(current: float, maximum: float) -> void:
	EventBus.player_stamina_changed.emit(current, maximum)


func _on_health_changed(current: float, maximum: float) -> void:
	EventBus.player_health_changed.emit(current, maximum)


func _on_died() -> void:
	state_machine.transition_to(&"Dead")
	EventBus.player_died.emit()


func _on_damaged(info: DamageInfo) -> void:
	if mount != null:
		return  # the cat carries the rider; knock-off is decided by the mount
	velocity += info.direction * info.knockback


func _on_draw_changed(ratio: float) -> void:
	var state := state_machine.current_state_name
	if ratio == 0.0 and state in [&"Aim", &"MountedAim"]:
		animator.play_bow(&"BowDraw", state == &"MountedAim")
	EventBus.bow_draw_changed.emit(ratio)


func _on_bow_fired(_arrow: Arrow, ratio: float) -> void:
	var state := state_machine.current_state_name
	if state in [&"Aim", &"MountedAim"]:
		animator.play_bow(&"BowRelease", state == &"MountedAim", ratio)
