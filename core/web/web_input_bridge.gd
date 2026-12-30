class_name WebInputBridge
extends Node
## Child of GameFlow and the single owner of mouse capture: captured while playing, visible on
## every other screen. It follows `state_changed`, which GameFlow emits inside the input that
## caused the transition, so the browser still counts the request as the player's gesture.
##
## In the browser it also pauses the game when Pointer Lock is lost (Escape never reaches the
## page while locked) and keeps `window.__grPlaying`, which the HTML shell reads to take the
## mouse back on a canvas click. Test pages that set `window.__grTelemetry = true` also get
## the run mirrored onto `window.__gr`. It only uses JavaScriptBridge objects, never script
## strings, so the page's content security policy needs no `unsafe-eval`.

## The browser `window`; null outside the browser. Tests assign a stand-in.
var window: Variant = null
## Makes the object published as `window.__gr`; tests replace it.
var object_factory: Callable = func() -> Variant: return JavaScriptBridge.create_object("Object")
## What the last transition asked for. The browser may refuse, and headless has no mouse.
var requested_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

var _flow: GameFlow = null
## Held here because JavaScript keeps no reference to a Godot callback.
var _lock_callback: Variant = null
var _telemetry: Variant = null
## Whether the page last reported the lock as held: only a held lock can be lost.
var _lock_held: bool = false
var _density_delay: float = 0.0


func _init() -> void:
	name = "WebInputBridge"


func _ready() -> void:
	_flow = get_parent() as GameFlow
	_flow.state_changed.connect(_on_state_changed)
	if OS.has_feature("web"):
		window = JavaScriptBridge.get_interface("window")
		_sync_density()
		_lock_callback = JavaScriptBridge.create_callback(_on_pointer_lock_js)
		window.__grOnPointerLockChange = _lock_callback
		_on_state_changed(_flow.state_name())


func _process(delta: float) -> void:
	if window != null:
		_density_delay -= delta
		if _density_delay <= 0.0:
			_sync_density()
	publish()


## Godot draws into the full Retina backing buffer. Use CSS units for the UI,
## not backing pixels (16 px would otherwise be 8 px on a 2x display). A tab
## can change screens or browser zoom without changing its logical bounds.
func _sync_density() -> void:
	_density_delay = 0.25
	var ratio: Variant = window.devicePixelRatio
	if not (ratio is float or ratio is int) or not is_finite(float(ratio)) or ratio <= 0:
		return
	var density := clampf(float(ratio), 1.0, 4.0)
	var root := get_window()
	if not is_equal_approx(root.content_scale_factor, density):
		root.content_scale_factor = density


## Losing the lock mid-run pauses. Every screen that releases it on purpose has already left
## the playing state, so those changes are ignored. A browser can also report "unlocked" for a
## request that is still on its way, which must not pause the run it is about to capture.
func on_pointer_lock_change(locked: bool) -> void:
	var lost: bool = _lock_held and not locked
	_lock_held = locked
	if lost:
		_flow.pause()


## Refreshes what the page can read about the run.
func publish() -> void:
	if window == null:
		return
	var warmup_done: bool = _flow.web_warmup == null or _flow.web_warmup.is_done
	window.__grWarmupDone = warmup_done
	if not _is_true(window.__grTelemetry):
		return
	if _telemetry == null:
		_telemetry = object_factory.call()
		window.__gr = _telemetry
	var player: Player = null
	if _flow.level() != null:
		player = _flow.level().get_node_or_null(^"Player") as Player
	_telemetry.state = String(_flow.state_name())
	_telemetry.act = GameState.current_act
	_telemetry.px = 0.0 if player == null else player.global_position.x
	_telemetry.pz = 0.0 if player == null else player.global_position.z
	_telemetry.hp = 0.0 if player == null else player.health.current
	_telemetry.pointerLocked = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	_telemetry.audioRunning = _is_true(window.__grAudioRunning)
	_telemetry.warmupDone = warmup_done


func _on_state_changed(state: StringName) -> void:
	var playing: bool = state == &"playing"
	requested_mouse_mode = Input.MOUSE_MODE_CAPTURED if playing else Input.MOUSE_MODE_VISIBLE
	Input.mouse_mode = requested_mouse_mode
	if window != null:
		window.__grPlaying = playing


## Anything but a boolean is not a report of the lock, so it must not pause the run.
func _on_pointer_lock_js(args: Array) -> void:
	if args.is_empty() or not args[0] is bool:
		return
	var locked: bool = args[0]
	on_pointer_lock_change(locked)


## A JavaScript value can be anything, or missing.
static func _is_true(value: Variant) -> bool:
	return value is bool and value
