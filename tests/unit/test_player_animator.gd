extends GutTest
## PlayerAnimator: the gnome ranger tree, the seated pose and the missing-clip fallback.

const PLAYER_SCENE: String = "res://actors/player/player.tscn"
const GLB: String = "res://assets/characters/gnome_ranger/gnome_ranger.glb"
const CANONICAL_CLIPS: Array[StringName] = [
	&"idle",
	&"walk",
	&"run",
	&"sprint",
	&"dodge_roll",
	&"attack_light_1",
	&"attack_light_2",
	&"attack_light_3",
	&"attack_heavy",
	&"bow_aim",
	&"bow_draw",
	&"bow_release",
	&"hit_react",
	&"death",
]

var _stats := CharacterStats.new()


func _stripped_model(clips: Array[StringName]) -> Node3D:
	var model := Node3D.new()
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	model.add_child(player)
	var library := AnimationLibrary.new()
	for clip: StringName in clips:
		var animation := Animation.new()
		animation.length = 1.0
		library.add_animation(clip, animation)
	player.add_animation_library(&"", library)
	add_child_autofree(model)
	return model


func test_player_scene_has_the_canonical_clips_and_no_placeholder() -> void:
	var player := (load(PLAYER_SCENE) as PackedScene).instantiate() as Player
	add_child_autofree(player)
	var clips := player.get_node("PlayerModel/GnomeRanger/AnimationPlayer") as AnimationPlayer
	assert_eq(player.melee._animation_player, clips, "runner resolves the model's player")
	for clip: StringName in CANONICAL_CLIPS:
		assert_true(clips.has_animation(clip), "clip %s" % clip)
	assert_null(player.get_node_or_null("PlayerModel/Placeholder"))
	for node_name: StringName in [
		&"Dodge", &"HitReact", &"Death", &"BowAim", &"Ride", &"KnockedOff"
	]:
		assert_true(player.animator.has_node_for(node_name), "node %s" % node_name)
	assert_eq(player.animator.warnings_logged, 0)
	assert_eq(
		player.animator.tree.callback_mode_process,
		AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS,
	)


func test_clips_carry_no_method_tracks() -> void:
	var player := (load(PLAYER_SCENE) as PackedScene).instantiate() as Player
	add_child_autofree(player)
	var clips := player.get_node("PlayerModel/GnomeRanger/AnimationPlayer") as AnimationPlayer
	for clip: StringName in CANONICAL_CLIPS:
		var animation: Animation = clips.get_animation(clip)
		for track in animation.get_track_count():
			assert_ne(animation.track_get_type(track), Animation.TYPE_METHOD, "%s" % clip)


func test_mounted_states_play_the_seated_pose() -> void:
	var model := (load(GLB) as PackedScene).instantiate() as Node3D
	add_child_autofree(model)
	var animator := PlayerAnimator.new()
	add_child_autofree(animator)
	animator.setup(model, _stats)
	var clips := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var seated: Animation = clips.get_animation(&"rider/seated")
	assert_not_null(seated, "seated clip authored in-repo")
	assert_eq(seated.get_track_count(), SeatedPose.BONES.size() + 1, "hips pos + 5 rotations")
	for state: StringName in [
		&"Mounting", &"Mounted", &"MountedSprint", &"MountedAim", &"Dismounting"
	]:
		assert_eq(Player.ANIM_NODES[state], &"Ride", "%s rides" % state)
	await wait_physics_frames(2)
	animator.play_for_state(&"Ride")
	await wait_physics_frames(2)
	assert_eq(animator.current_node(), &"Ride")
	animator.play_for_state(&"KnockedOff")
	await wait_physics_frames(2)
	assert_eq(animator.current_node(), &"KnockedOff")
	assert_eq(animator.warnings_logged, 0)


func test_mounted_model_is_lifted_visually_and_restored() -> void:
	var player := (load(PLAYER_SCENE) as PackedScene).instantiate() as Player
	add_child_autofree(player)
	await wait_physics_frames(1)
	var rest: Vector3 = player.model.position
	var layer: int = player.collision_layer
	var cat := CatMount.new()
	autofree(cat)
	player.begin_ride(cat)
	assert_eq(player.model.position, rest + player.mounted_model_offset)
	assert_eq(player.collision_layer, 0, "collision untouched by the visual lift")
	player.end_ride()
	assert_eq(player.model.position, rest)
	assert_eq(player.collision_layer, layer)


func test_missing_clips_fall_back_to_locomotion_with_one_warning() -> void:
	var animator := PlayerAnimator.new()
	add_child_autofree(animator)
	animator.setup(_stripped_model([&"idle"]), _stats)
	await wait_physics_frames(2)
	assert_true(animator.has_node_for(PlayerAnimator.LOCOMOTION))
	assert_false(animator.has_node_for(&"Dodge"))
	assert_false(animator.has_node_for(&"Ride"), "no skeleton, no seated pose")
	for state: StringName in [&"Dodge", &"Ride", &"Death", &"HitReact"]:
		animator.play_for_state(state)
		await wait_physics_frames(2)
		assert_eq(animator.current_node(), PlayerAnimator.LOCOMOTION, "%s falls back" % state)
	animator.play_clip(&"attack_light_1")
	await wait_physics_frames(2)
	assert_eq(animator.current_node(), PlayerAnimator.LOCOMOTION)
	assert_eq(animator.warnings_logged, 1, "exactly one warning")


func test_no_clips_and_no_player_do_not_crash() -> void:
	var animator := PlayerAnimator.new()
	add_child_autofree(animator)
	animator.setup(_stripped_model([]), _stats)
	await wait_physics_frames(2)
	animator.play_for_state(&"Dodge")
	await wait_physics_frames(2)
	assert_eq(animator.current_node(), PlayerAnimator.LOCOMOTION)
	var bare := PlayerAnimator.new()
	add_child_autofree(bare)
	var empty := Node3D.new()
	add_child_autofree(empty)
	bare.setup(empty, _stats)
	bare.play_for_state(&"Dodge")
	assert_eq(bare.current_node(), &"")
	assert_eq(bare.warnings_logged, 1)


func test_partial_rig_uses_available_legacy_clips_before_locomotion() -> void:
	var animator := PlayerAnimator.new()
	add_child_autofree(animator)
	# A legacy rig with Dodge and BowAim clips only: no backstep, no bow_draw, no skeleton.
	var model := _stripped_model([&"idle", &"dodge_roll", &"bow_aim"])
	var marker := Node3D.new()
	marker.name = "Marker"
	model.add_child(marker)
	var clips := model.get_node("AnimationPlayer") as AnimationPlayer
	for clip: StringName in [&"dodge_roll", &"bow_aim"]:
		var take := clips.get_animation(clip)
		var track := take.add_track(Animation.TYPE_POSITION_3D)
		take.track_set_path(track, ^"Marker")
		take.position_track_insert_key(track, 0, Vector3.UP if clip == &"bow_aim" else Vector3.BACK)
	animator.setup(model, _stats)
	await wait_physics_frames(2)
	assert_true(animator.has_node_for(&"Dodge"), "Dodge clip present")
	animator.play_for_state(&"Backstep")
	await wait_physics_frames(2)
	assert_eq(animator.current_node(), &"Dodge", "Backstep falls back to Dodge")
	assert_eq(marker.position, Vector3.BACK)
	assert_eq(animator.warnings_logged, 0, "a usable fallback is not a warning")
	animator.play_for_state(&"BowDraw")
	await wait_physics_frames(2)
	assert_eq(animator.current_node(), &"BowAim", "BowDraw falls back to BowAim")
	assert_eq(animator.warnings_logged, 0)
	assert_eq(marker.position, Vector3.UP)
