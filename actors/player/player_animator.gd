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
const SEATED_LIBRARY: StringName = &"rider"

var tree: AnimationTree = null
## How many fallback warnings were logged (at most one).
var warnings_logged: int = 0

var _playback: AnimationNodeStateMachinePlayback = null
var _nodes: Dictionary = {}
var _top_speed: float = 6.0
var _warned: bool = false


## Builds the tree under `model` from its AnimationPlayer. Safe with few or no clips.
func setup(model: Node, stats: CharacterStats) -> void:
	var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if player == null:
		_warn_once("no AnimationPlayer on the player model")
		return
	_top_speed = maxf(stats.sprint_speed, 0.01)
	var seated: StringName = _add_seated_clip(player)
	var root := AnimationNodeStateMachine.new()
	root.add_node(LOCOMOTION, _build_locomotion(player, stats))
	_nodes[LOCOMOTION] = true
	for node_name: StringName in NODE_CLIPS:
		if player.has_animation(NODE_CLIPS[node_name]):
			var clip := AnimationNodeAnimation.new()
			clip.animation = NODE_CLIPS[node_name]
			_add_node(root, node_name, clip)
	for node_name: StringName in SEATED_NODES:
		var base: StringName = SEATED_NODES[node_name]
		if seated != &"" and player.has_animation(base):
			_add_node(root, node_name, _build_seated(player, base, seated))
	tree = AnimationTree.new()
	tree.name = "AnimationTree"
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	model.add_child(tree)
	tree.tree_root = root
	tree.anim_player = tree.get_path_to(player)
	tree.active = true
	for node_name: StringName in SEATED_NODES:
		if _nodes.has(node_name):
			tree.set("parameters/%s/blend/blend_amount" % node_name, 1.0)
	_playback = tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	_playback.start(LOCOMOTION)


## Feeds the body-local horizontal velocity (x right, z back) to the locomotion blend.
func set_velocity(local: Vector3) -> void:
	if tree != null:
		# BlendSpace2D axes: x = strafe right, y = forward speed, both as a fraction of sprint.
		tree.set("parameters/Locomotion/blend_position", Vector2(local.x, -local.z) / _top_speed)


## Plays the node for a player state; a state without a node plays `Locomotion` and logs
## one warning when it is a clip that is missing.
func play_for_state(target: StringName) -> void:
	if _playback == null:
		return
	if not _nodes.has(target):
		if target != LOCOMOTION:
			_warn_once("no animation node '%s'; playing Locomotion" % target)
		target = LOCOMOTION
	var current: StringName = _playback.get_current_node()
	if current == target:
		return
	if current == LOCOMOTION:
		_playback.travel(target)
	else:
		_playback.start(target)  # one-shot nodes have no authored exits


## Starts the clip node `node_name` right away (attack clips requested by the runner).
func play_clip(node_name: StringName) -> void:
	if _playback == null or node_name.is_empty():
		return
	if _nodes.has(node_name):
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


func _build_locomotion(player: AnimationPlayer, stats: CharacterStats) -> AnimationNodeBlendSpace2D:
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
				_clip(point[0]), Vector2(0, float(point[1]) / _top_speed), -1, point[0]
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


## Seated legs over an upper-body clip: a Blend2 filtered to the bones [SeatedPose] keys.
func _build_seated(player: AnimationPlayer, base: StringName, seated: StringName) -> AnimationNode:
	var blend := AnimationNodeBlendTree.new()
	var mix := AnimationNodeBlend2.new()
	mix.filter_enabled = true
	var skeleton := _find_skeleton(player)
	var prefix: String = str(player.get_node(player.root_node).get_path_to(skeleton)) + ":"
	for bone: StringName in SeatedPose.BONES:
		mix.set_filter_path(NodePath(prefix + bone), true)
	blend.add_node(&"base", _clip(base))
	blend.add_node(&"seat", _clip(seated))
	blend.add_node(&"blend", mix)
	blend.connect_node(&"blend", 0, &"base")
	blend.connect_node(&"blend", 1, &"seat")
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
	var library := AnimationLibrary.new()
	library.add_animation(SeatedPose.CLIP, clip)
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
	node.animation = clip_name
	return node
