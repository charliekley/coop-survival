extends GutTest
## Settings defaults that depend on the machine.


func test_integrated_gpus_default_to_low_graphics() -> void:
	assert_eq(Settings.default_graphics_preset(RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU), "low")
	assert_eq(Settings.default_graphics_preset(RenderingDevice.DEVICE_TYPE_DISCRETE_GPU), "medium")
	assert_eq(Settings.default_graphics_preset(RenderingDevice.DEVICE_TYPE_OTHER), "medium")
