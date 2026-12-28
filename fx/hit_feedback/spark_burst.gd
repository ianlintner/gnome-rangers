class_name SparkBurst
extends Node3D
## One-shot pooled hit spark. Both GPU and CPU emitters share the same process material;
## the CPU path is selected on software renderers (lavapipe/llvmpipe) used by captures.

## Test override for the emitter choice: -1 detects, 0 forces GPU, 1 forces CPU.
static var cpu_override: int = -1

@onready var _gpu: GPUParticles3D = $GPU
@onready var _cpu: CPUParticles3D = $CPU


func _ready() -> void:
	# CPUParticles3D has no process_material property, so the .tscn process material
	# is ignored by the software-renderer emitter. Copy the configured emitter
	# settings from the GPU node so lavapipe/llvmpipe produces the same outward burst.
	_cpu.convert_from_particles(_gpu)
	# Both nodes are born emitting; nothing runs until a hit, and the unused one never.
	_gpu.emitting = false
	_cpu.emitting = false
	_gpu.visible = not _uses_cpu_particles()
	_cpu.visible = not _gpu.visible


## Fires the burst at a world-space contact point. `strength` scales the particle count
## slightly so a heavy hit reads differently from a light one, without changing gameplay.
func play(world_position: Vector3, strength: float) -> void:
	global_position = world_position
	var software: bool = _uses_cpu_particles()
	_gpu.visible = not software
	_cpu.visible = software
	var amount: int = int(round(clampf(12.0 + strength * 0.3, 12.0, 20.0)))
	# Only the live emitter is touched: changing a count frees its particle buffers.
	if software:
		_cpu.amount = amount
		_cpu.restart()
	else:
		_gpu.amount = amount
		_gpu.restart()


func _uses_cpu_particles() -> bool:
	if cpu_override >= 0:
		return cpu_override == 1
	return _needs_cpu_particles(
		OS.has_feature("web"),
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name()
	)


## The browser and the Compatibility renderer stall on GPU particles; software renderers
## do not draw them.
static func _needs_cpu_particles(web: bool, method: String, adapter_name: String) -> bool:
	var adapter: String = adapter_name.to_lower()
	return (
		web
		or method == "gl_compatibility"
		or adapter.contains("lavapipe")
		or adapter.contains("llvmpipe")
		or adapter.contains("swiftshader")
	)
