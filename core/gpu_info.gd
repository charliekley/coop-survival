class_name GpuInfo
extends RefCounted
## What kind of graphics hardware this PC draws on. No dependencies, so autoloads can use it.

## Name fragments of integrated GPUs, for the OpenGL renderer, which reports no adapter type.
const INTEGRATED_NAMES: PackedStringArray = ["iris", "uhd graphics", "hd graphics", "intel(r) graphics",
	"radeon(tm) graphics", "radeon graphics", "vega 8", "vega 7", "adreno"]


## True when this PC draws on a laptop-class GPU that shares system memory.
static func is_integrated_gpu() -> bool:
	return is_integrated(RenderingServer.get_video_adapter_type(), RenderingServer.get_video_adapter_name())


static func is_integrated(adapter_type: int, adapter_name: String) -> bool:
	if adapter_type == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return true
	if adapter_type != RenderingDevice.DEVICE_TYPE_OTHER:
		return false
	var lower := adapter_name.to_lower()
	for fragment: String in INTEGRATED_NAMES:
		if lower.contains(fragment):
			return true
	return false
