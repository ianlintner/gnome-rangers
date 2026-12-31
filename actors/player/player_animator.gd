class_name PlayerAnimator
extends Node
## Builds the player's AnimationTree at runtime from the clips the model's own
## AnimationPlayer has (the gnome ranger GLB) and plays them for the player's states.
##
## Same pattern as [MountAnimator]: a state machine with a `Locomotion` blend space (idle,
## walk, run, sprint placed at the speeds in [CharacterStats]) plus one node per one-shot
## clip. A clip the model lacks is skipped; its state then keeps playing `Locomotion` and a
## single warning is logged. `Ride` and `KnockedOff` blend the seated leg pose over an
## upper-body clip so the rider's arms stay free for the bow.
##
## The tree runs on the physics tick, so animation never depends on the render frame rate.
## It does not time hits: the clips carry no method tracks and [AttackRunner] follows the
## windup/active/recovery numbers in AttackData.

const LOCOMOTION: StringName = &"Locomotion"
const RIDE: StringName = &"Ride"
## Animation-tree node -> clip name for plain one-clip nodes.
const NODE_CLIPS: Dictionary = {
	&"Dodge": &"dodge_roll",
	&"attack_light_1": &"attack_light_1",
	&"attack_light_2": &"attack_light_2",
	&"attack_light_3": &"attack_light_3",
	&"attack_heavy": &"attack_heavy",
	&"BowAim": &"bow_aim",
	&"BowDraw": &"bow_draw",
	&"BowRelease": &"bow_release",
	&"HitReact": &"hit_react",
	&"Death": &"death",
}
## Seated nodes -> the clip that keeps playing on the rider's upper body.
const SEATED_NODES: Dictionary = {RIDE: &"idle", &"KnockedOff": &"hit_react"}
const NEXT_CUT: Dictionary = {
	&"attack_light_1": &"attack_light_2", &"attack_light_2": &"attack_light_3"
}
const BOW_NODES: Array[StringName] = [&"BowAim", &"BowDraw", &"BowRelease"]
const LEGACY: Dictionary = {&"Backstep": &"Dodge", &"BowDraw": &"BowAim", &"BowRelease": &"BowAim"}
const SEATED_LIBRARY: StringName = &"rider"

var tree: AnimationTree = null
## How many fallback warnings were logged (at most one).
var warnings_logged: int = 0

var _playback: AnimationNodeStateMachinePlayback = null
var _nodes: Dictionary = {}
var _top_speed: float = 6.0
var _warned: bool = false
var _visual: Node3D
var _visual_rest: Vector3
var _gear: RangerGear
var _library: AnimationLibrary
var _motion: RangerMotion
var _has_seat := false
var _seat_shift := Vector3.ZERO
var _releasing := false
var _stow_after_shot: StringName = &""


## Builds the tree under `model` from its AnimationPlayer. Safe with few or no clips.
func setup(
	model: Node, stats: CharacterStats, moves: MeleeMoveset = null, bow: BowData = null
) -> void:
	var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if player == null:
		_warn_once("no AnimationPlayer on the player model")
		return
	_top_speed = maxf(stats.sprint_speed, 0.01)
	var seated: StringName = _add_seated_clip(player)
	var rig := _find_skeleton(player)
	if (
		rig != null
		and rig.find_bone(&"mixamorig_RightHandMiddle4") >= 0
		and rig.find_bone(&"mixamorig_LeftHandMiddle4") >= 0
		and player.has_animation(&"idle")
		and player.has_animation(&"walk")
		and player.has_animation(&"run")
		and player.has_animation(&"sprint")
		and player.has_animation(&"dodge_roll")
	):
		_visual = player.get_node(player.root_node) as Node3D
		_visual_rest = _visual.position
		_gear = RangerGear.new()
		player.get_node(player.root_node).add_child(_gear)
		_gear.setup(rig)
		_motion = RangerMotion.new()
		_motion.install(player, stats, moves, bow)
		_library = player.get_animation_library(&"ranger")
	var root := AnimationNodeStateMachine.new()
	_has_seat = seated != &""
	var movement: AnimationRootNode = _build_locomotion(player, stats)
	if _has_seat:
		# On landing, the hips are standing but the legs are still unfolding.
		movement = _build_seated(player, movement, &"rider/step_down")
	root.add_node(LOCOMOTION, movement)
	_nodes[LOCOMOTION] = true
	for node_name: StringName in NODE_CLIPS:
		if player.has_animation(NODE_CLIPS[node_name]):
			_add_node(root, node_name, _clip(NODE_CLIPS[node_name]))
	if player.has_animation(&"ranger/bow_draw"):
		_add_node(root, &"Archery", _bow_overlay(player, _build_locomotion(player, stats, true)))
		if seated != &"":
			var ride := _build_seated(player, _clip(&"idle"), seated)
			_add_node(root, &"MountedArchery", _bow_overlay(player, ride))
	if player.has_animation(&"ranger/backstep"):
		_add_node(root, &"Backstep", _clip(&"backstep"))
	# Carry a buffered combo through the previous follow-through instead of
	# snapping back to the idle wrist/guard between cuts.
	for first: StringName in NEXT_CUT:
		if _nodes.has(first) and _nodes.has(NEXT_CUT[first]):
			var chain := AnimationNodeStateMachineTransition.new()
			chain.xfade_time = 0.075
			root.add_transition(first, NEXT_CUT[first], chain)
	if player.has_animation(&"ranger/charge"):
		_add_node(root, &"HeavyCharge", _clip(&"charge"))
	for node_name: StringName in SEATED_NODES:
		var base: StringName = SEATED_NODES[node_name]
		if seated != &"" and player.has_animation(base):
			_add_node(root, node_name, _build_seated(player, _clip(base), seated))
	tree = AnimationTree.new()
	tree.name = "AnimationTree"
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	model.add_child(tree)
	tree.tree_root = root
	tree.anim_player = tree.get_path_to(player)
	if _gear != null:
		# Follow every physics sample, even when several ticks precede a render.
		tree.mixer_applied.connect(_gear.follow_hands)
		tree.animation_finished.connect(_on_clip_finished)
	tree.active = true
	for node_name: StringName in [RIDE, &"KnockedOff", &"Archery", &"MountedArchery"]:
		if _nodes.has(node_name) and root.get_node(node_name) is AnimationNodeBlendTree:
			tree.set("parameters/%s/blend/blend_amount" % node_name, 1.0)
	if _nodes.has(&"MountedArchery"):
		tree.set("parameters/MountedArchery/base/blend/blend_amount", 1.0)
	_playback = tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	_playback.start(LOCOMOTION)


## A change in collision ownership must not pop the rider in or out of the saddle.
## Only move the skinned model; its parent keeps the mount socket and hitbox contract.
func pose_rider(
	seated: float = 1.0, offset: Vector3 = Vector3.ZERO, stepping_down: bool = false
) -> void:
	if _visual != null:
		_visual.position = _visual_rest + offset
		# Entry still shows Ride. Offset the hips from the first grounded sample.
		if stepping_down and seated < 1.0:
			_visual.position += _seat_shift * seated
	if tree != null and _nodes.has(RIDE):
		tree.set("parameters/Ride/blend/blend_amount", seated)
	if tree != null and _has_seat:
		tree.set("parameters/Locomotion/blend/blend_amount", seated if stepping_down else 0.0)


## Feeds the body-local horizontal velocity (x right, z back) to the locomotion blend.
func set_velocity(local: Vector3) -> void:
	if tree != null:
		# BlendSpace2D axes: x = strafe right, y = forward speed, both as a fraction of sprint.
		var speed := Vector2(local.x, -local.z) / _top_speed
		var path := "Locomotion/base" if _has_seat else "Locomotion"
		tree.set("parameters/%s/blend_position" % path, speed)
		if _nodes.has(&"Archery"):
			tree.set("parameters/Archery/base/blend_position", speed)


## Only switch the upper layer. Restarting the locomotion base at release
## resets the pelvis under the archer and teleports both hands.
func play_bow(action: StringName, mounted: bool, ratio: float = 0.0) -> void:
	var stance := &"MountedArchery" if mounted else &"Archery"
	if not _nodes.has(stance):
		play_for_state(RIDE if mounted else action)
		return
	_stow_after_shot = &""
	if action == &"BowAim" and _releasing and current_node() == stance:
		return  # re-entering during the same loose; it ends at the nock pose
	_releasing = action == &"BowRelease"
	if _releasing:
		_motion.prepare_release(ratio)
	if current_node() != stance:
		_playback.start(stance)
	var path := "parameters/%s/overlay/playback" % stance
	var arms := tree.get(path) as AnimationNodeStateMachinePlayback
	arms.start(action)
	_gear.show_for(action, mounted)


func _on_clip_finished(clip: StringName) -> void:
	if clip == &"ranger/bow_release" and _releasing:
		_releasing = false
		if _stow_after_shot != &"":
			play_for_state(_stow_after_shot)


## Plays the node for a player state; a state without a node plays `Locomotion` and logs
## one warning when it is a clip that is missing.
func play_for_state(target: StringName, finish_shot: bool = false) -> void:
	if finish_shot and _releasing:
		_stow_after_shot = target
		return
	_releasing = false
	_stow_after_shot = &""
	if _playback == null:
		return
	if not _nodes.has(target) and LEGACY.has(target):
		target = LEGACY[target]
	if not _nodes.has(target):
		if target != LOCOMOTION:
			_warn_once("no animation node '%s'; playing Locomotion" % target)
		target = LOCOMOTION
	if _gear != null:
		_gear.show_for(target)
	var current: StringName = _playback.get_current_node()
	if current == target:
		return
	# Travel via Locomotion defers the first sample by a tick and resets
	# the weapon rotation in between. A tap can already be over by then.
	if current == LOCOMOTION and target != &"HeavyCharge":
		_playback.travel(target)
	else:
		_playback.start(target)  # one-shot nodes have no authored exits


## Starts the clip node `node_name` right away (attack clips requested by the runner).
func play_clip(node_name: StringName, charge: float = 0.0) -> void:
	if _playback == null or node_name.is_empty():
		return
	if _nodes.has(node_name):
		_releasing = false
		_stow_after_shot = &""
		if node_name == &"attack_heavy" and _motion != null:
			_motion.prepare_swing(charge)
		if _gear != null:
			_gear.show_for(node_name)
		if NEXT_CUT.get(current_node(), &"") == node_name:
			_playback.travel(node_name)
		else:
			_playback.start(node_name)
	else:
		_warn_once("no animation node '%s'" % node_name)


## True when the tree has a node for `node_name` (tests and fallbacks).
func has_node_for(node_name: StringName) -> bool:
	return _nodes.has(node_name)


## The animation-tree node currently playing, or empty without a tree.
func current_node() -> StringName:
	return _playback.get_current_node() if _playback != null else &""


func _add_node(
	root: AnimationNodeStateMachine, node_name: StringName, node: AnimationRootNode
) -> void:
	root.add_node(node_name, node)
	root.add_transition(LOCOMOTION, node_name, AnimationNodeStateMachineTransition.new())
	root.add_transition(node_name, LOCOMOTION, AnimationNodeStateMachineTransition.new())
	_nodes[node_name] = true


func _warn_once(message: String) -> void:
	if _warned:
		return
	_warned = true
	warnings_logged += 1
	push_warning("PlayerAnimator: %s" % message)


func _build_locomotion(
	player: AnimationPlayer, stats: CharacterStats, aiming: bool = false
) -> AnimationNodeBlendSpace2D:
	var space := AnimationNodeBlendSpace2D.new()
	space.min_space = Vector2(-1, -1)
	space.max_space = Vector2(1, 1)
	# Forward line: idle at rest, walk at half the move speed, run at the move speed
	# (player_stats move_speed) and sprint at the sprint speed.
	var points: Array = [
		[&"idle", 0.0],
		[&"walk", stats.move_speed * 0.5],
		[&"run", stats.move_speed],
		[&"sprint", stats.sprint_speed],
	]
	for point: Array in points:
		if player.has_animation(point[0]):
			space.add_blend_point(
				_clip(&"stance" if aiming and point[0] == &"idle" else point[0]),
				Vector2(0, float(point[1]) / _top_speed),
				-1,
				point[0]
			)
	if player.has_animation(&"walk"):
		# Strafing and backing up play the walk at move-speed pace.
		var side: float = stats.move_speed / _top_speed
		var strafes: Dictionary = {
			&"strafe_right": Vector2(side, 0),
			&"strafe_left": Vector2(-side, 0),
			&"walk_back": Vector2(0, -side),
		}
		for point_name: StringName in strafes:
			space.add_blend_point(_clip(&"walk"), strafes[point_name], -1, point_name)
	return space


func _bow_overlay(player: AnimationPlayer, base: AnimationRootNode) -> AnimationNodeBlendTree:
	var rig := _find_skeleton(player)
	var spine := rig.find_bone(&"Spine")
	var upper: Array[NodePath] = []
	var take := player.get_animation(&"ranger/bow_draw")
	for track: int in take.get_track_count():
		var path := take.track_get_path(track)
		var bone := rig.find_bone(path.get_subname(0))
		while bone >= 0 and bone != spine:
			bone = rig.get_bone_parent(bone)
		if bone == spine:
			upper.append(path)
	var arms := AnimationNodeStateMachine.new()
	for action: StringName in BOW_NODES:
		arms.add_node(action, _clip(NODE_CLIPS[action]))
	return _overlay(base, arms, upper)


func _build_seated(
	player: AnimationPlayer, base: AnimationRootNode, seated: StringName
) -> AnimationNodeBlendTree:
	var lower: Array[NodePath] = []
	var clip := player.get_animation(seated)
	for track: int in clip.get_track_count():
		lower.append(clip.track_get_path(track))
	return _overlay(base, _clip(seated), lower)


func _overlay(
	base: AnimationRootNode, overlay: AnimationRootNode, paths: Array[NodePath]
) -> AnimationNodeBlendTree:
	var blend := AnimationNodeBlendTree.new()
	var mix := AnimationNodeBlend2.new()
	mix.filter_enabled = true
	for path: NodePath in paths:
		mix.set_filter_path(path, true)
	blend.add_node(&"base", base)
	blend.add_node(&"overlay", overlay)
	blend.add_node(&"blend", mix)
	blend.connect_node(&"blend", 0, &"base")
	blend.connect_node(&"blend", 1, &"overlay")
	blend.connect_node(&"output", 0, &"blend")
	return blend


## Adds the seated clip to the model's player; returns its name or empty without a skeleton.
func _add_seated_clip(player: AnimationPlayer) -> StringName:
	var skeleton := _find_skeleton(player)
	if skeleton == null:
		return &""
	var clip: Animation = SeatedPose.build(skeleton, player.get_node(player.root_node))
	if clip == null:
		return &""
	# Use the imported tracks' exact identity. AnimationMixer caches by path, so
	# Armature/GeneralSkeleton and %GeneralSkeleton create *two* writers to the
	# same bone. The inactive seated clip then resets the moving legs to rest.
	var root := player.get_node(player.root_node)
	var prefix := str(root.get_path_to(skeleton)) + ":"
	if player.has_animation(&"idle"):
		var idle := player.get_animation(&"idle")
		for i: int in idle.get_track_count():
			var path := idle.track_get_path(i)
			if path.get_subname_count() > 0 and path.get_subname(0) == SeatedPose.HIPS:
				prefix = String(path.get_concatenated_names()) + ":"
				break
	for track: int in clip.get_track_count():
		var bone := clip.track_get_path(track).get_subname(0)
		clip.track_set_path(track, NodePath(prefix + bone))
	var library := AnimationLibrary.new()
	library.add_animation(SeatedPose.CLIP, clip)
	var shift := SeatedPose.add_step_down(library, player) * skeleton.motion_scale
	var model := root.get_parent() as Node3D
	if model != null and skeleton.is_inside_tree():
		_seat_shift = model.global_basis.inverse() * (skeleton.global_basis * shift)
	if not player.has_animation_library(SEATED_LIBRARY):
		player.add_animation_library(SEATED_LIBRARY, library)
	return StringName("%s/%s" % [SEATED_LIBRARY, SeatedPose.CLIP])


func _find_skeleton(player: AnimationPlayer) -> Skeleton3D:
	var root: Node = player.get_node_or_null(player.root_node)
	if root == null:
		return null
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	return null if found.is_empty() else found[0] as Skeleton3D


func _clip(clip_name: StringName) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = (
		StringName("ranger/" + clip_name)
		if _library != null and _library.has_animation(clip_name)
		else clip_name
	)
	return node
