class_name SparkBurst
extends Node3D
## One-shot pooled hit spark. Both GPU and CPU emitters share the same process material;
## the CPU path is selected on software renderers (lavapipe/llvmpipe) used by captures.

@onready var _gpu: GPUParticles3D = $GPU
@onready var _cpu: CPUParticles3D = $CPU


func _ready() -> void:
	# CPUParticles3D has no process_material property, so the .tscn process material
	# is ignored by the software-renderer emitter. Copy the configured emitter
	# settings from the GPU node so lavapipe/llvmpipe produces the same outward burst.
	_cpu.convert_from_particles(_gpu)


## Fires the burst at a world-space contact point. `strength` scales the particle count
## slightly so a heavy hit reads differently from a light one, without changing gameplay.
func play(world_position: Vector3, strength: float) -> void:
	global_position = world_position
	var software: bool = _uses_cpu_particles()
	_gpu.visible = not software
	_cpu.visible = software
	var amount: int = int(round(clampf(12.0 + strength * 0.3, 12.0, 20.0)))
	_gpu.amount = amount
	_cpu.amount = amount
	if software:
		_cpu.restart()
	else:
		_gpu.restart()


func _uses_cpu_particles() -> bool:
	var adapter: String = RenderingServer.get_video_adapter_name().to_lower()
	return (
		adapter.contains("lavapipe")
		or adapter.contains("llvmpipe")
		or adapter.contains("swiftshader")
	)
