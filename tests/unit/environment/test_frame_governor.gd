extends GutTest
## FrameGovernor: when the 3D resolution drops and comes back.

const SLOW := 0.05
const FAST := 0.0167

var gov: FrameGovernor


func before_each() -> void:
	gov = FrameGovernor.new()
	autofree(gov)
	_run(FAST, FrameGovernor.WARMUP_S + 0.1)


func _run(delta: float, seconds: float) -> void:
	for i in ceili(seconds / delta):
		gov.sample(delta)


func test_slow_frames_lower_the_resolution_to_a_floor() -> void:
	assert_eq(gov.step, 0)
	_run(SLOW, FrameGovernor.WINDOW_S + 0.2)
	assert_eq(gov.step, 1)
	_run(SLOW, 60.0)
	assert_eq(gov.step, FrameGovernor.STEPS.size() - 1)
	assert_almost_eq(gov.factor(), 0.65, 0.001)


func test_hitches_and_loading_are_ignored() -> void:
	for i in 40:
		gov.sample(0.6)
	assert_eq(gov.step, 0)
	gov.reset()
	_run(SLOW, FrameGovernor.WARMUP_S - 1.0)
	assert_eq(gov.step, 0, "still warming up")


func test_recovery_is_slow_and_backs_off() -> void:
	_run(SLOW, FrameGovernor.WINDOW_S + 0.2)
	_run(FAST, FrameGovernor.RECOVER_S * 0.7)
	assert_eq(gov.step, 1, "too soon")
	_run(FAST, FrameGovernor.RECOVER_S * 0.6)
	assert_eq(gov.step, 0)
	_run(SLOW, FrameGovernor.WINDOW_S * 2.2)
	assert_gt(gov.step, 0)
	var low := gov.step
	_run(FAST, FrameGovernor.RECOVER_S * 1.3)
	assert_eq(gov.step, low, "the second recovery waits twice as long")


func test_middling_frames_hold_steady() -> void:
	_run(SLOW, FrameGovernor.WINDOW_S + 0.2)
	_run(0.027, 200.0)
	assert_eq(gov.step, 1)
