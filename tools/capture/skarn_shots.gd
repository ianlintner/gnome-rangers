extends SceneTree
## Standalone Skarn readability shots through the game's own third-person camera: the gnome at
## 14 m during the volley windup and at 3 m during the sweep windup, in the sandbox forest.
##
## Game classes are left untyped: a `-s` script compiles before the autoloads exist.
##
## Usage: xvfb-run -a godot --path . --fixed-fps 30 --rendering-method gl_compatibility
## -s tools/capture/skarn_shots.gd -- <out_dir>

const SIZE := Vector2i(1280, 720)
const SANDBOX: String = "res://levels/sandbox/sandbox.tscn"
const SKARN: String = "res://actors/bosses/briar_hunter/skarn.tscn"
const MOVE: String = "res://actors/bosses/briar_hunter/moves/%s.tres"
## Shot name to [distance in metres, move whose windup is shown].
const SHOTS: Dictionary = {
	"skarn_14m_volley": [14.0, "javelin_volley"],
	"skarn_3m_sweep": [3.0, "briar_sweep"],
}
const SETTLE_FRAMES: int = 45
## How far through the windup the frame is taken.
const WINDUP_SHARE: float = 0.75


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("skarn_shots.gd: usage: -- <out_dir>")
		quit(2)
		return
	_run(args[0])


func _run(out_dir: String) -> void:
	await process_frame  # nodes added during _initialize are not ready yet
	DirAccess.make_dir_recursive_absolute(out_dir)
	for shot: String in SHOTS:
		var viewport := SubViewport.new()
		viewport.size = SIZE
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(viewport)
		await _shoot(viewport, SHOTS[shot][0], SHOTS[shot][1])
		await RenderingServer.frame_post_draw
		var path: String = out_dir.path_join(shot + ".png")
		var err: Error = viewport.get_texture().get_image().save_png(path)
		print("skarn_shots.gd: %s (error %d)" % [path, err])
		paused = false
		viewport.queue_free()
		await process_frame
	quit(0)


func _shoot(viewport: SubViewport, distance: float, move_id: String) -> void:
	var level: Node = (load(SANDBOX) as PackedScene).instantiate()
	for unwanted: String in ["Actors", "CatMount", "Dummies", "Camera", "Canopy"]:
		level.get_node(unwanted).free()
	var player := level.get_node("Player") as Node3D
	player.position = Vector3(0.0, 0.0, distance)
	viewport.add_child(level)
	var boss := (load(SKARN) as PackedScene).instantiate() as Node3D
	boss.rotation.y = PI  # faces +Z, toward the player
	level.add_child(boss)
	boss.target = player
	var view: Node = level.get_node("ThirdPersonCamera")
	view.yaw = 0.0
	view.lock_target = boss.get_node("LockOnTarget") as Node3D  # framed as in a real fight
	view.camera.make_current()
	await _frames(SETTLE_FRAMES)
	var move: Resource = load(MOVE % move_id)
	# Through the Attack state, so the idle loop does not replace the windup clip.
	boss.current_move = move
	boss.state_machine.transition_to(&"Attack")
	await _frames(int(move.attack.windup * WINDUP_SHARE * 30.0))
	paused = true
	await process_frame


func _frames(count: int) -> void:
	for _i: int in count:
		await process_frame
