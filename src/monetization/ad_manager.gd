extends Node

signal mock_fullscreen_requested(request_id: int, rewarded: bool)
signal mock_fullscreen_closed(request_id: int)
signal mock_reward_earned(request_id: int, reward: Reward)

enum Reward { REVIVE, TANK_AIRDROP, HELICOPTER_AIRDROP, MISSION_MULTIPLIER, CLEAR_HEAT, REFILL }
enum Transition { MISSION_SUMMARY, RESPAWN }

const INTERSTITIAL_COOLDOWN_MS: int = 150_000
const POST_REWARD_GAP_MS: int = 30_000
const FULLSCREEN_LOCK: StringName = &"fullscreen_ad"

var mock_enabled: bool:
	get:
		return _mock_enabled

var _mock_enabled: bool = false
var _sequence: int = 0
var _active_id: int = 0
var _active_reward: Reward
var _rewarded: bool = false
var _verified: bool = false
var _last_interstitial: int = 0
var _last_rewarded: int = -POST_REWARD_GAP_MS


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var desktop: bool = OS.has_feature("pc") and not OS.has_feature("web")
	_mock_enabled = desktop and OS.is_debug_build() and "--mock-ads" in OS.get_cmdline_user_args()
	_last_interstitial = Time.get_ticks_msec()


func request_mock_reward(reward: Reward) -> bool:
	if not _mock_enabled or _active_id != 0:
		return false
	_active_reward = reward
	_open_mock(true)
	return true


func request_mock_interstitial(transition: Transition) -> bool:
	if not _mock_enabled or _active_id != 0 or SaveManager.has_ads_removed():
		return false
	var valid_transition: bool = (
		(transition == Transition.MISSION_SUMMARY and GameManager.state == GameManager.State.MISSION_SUMMARY)
		or (transition == Transition.RESPAWN and GameManager.state == GameManager.State.RESPAWNING)
	)
	var now: int = Time.get_ticks_msec()
	if not valid_transition or now - _last_interstitial < INTERSTITIAL_COOLDOWN_MS:
		return false
	if now - _last_rewarded < POST_REWARD_GAP_MS:
		return false
	_last_interstitial = now
	_open_mock(false)
	return true


func finish_mock_reward(request_id: int) -> void:
	if request_id <= 0 or request_id != _active_id or not _rewarded or _verified:
		return
	_verified = true
	mock_reward_earned.emit(request_id, _active_reward)
	close_mock(request_id)


func close_mock(request_id: int) -> void:
	if request_id <= 0 or request_id != _active_id:
		return
	if _rewarded:
		_last_rewarded = Time.get_ticks_msec()
	_active_id = 0
	_rewarded = false
	_verified = false
	AudioManager.set_mute_reason(FULLSCREEN_LOCK, false)
	GameManager.set_pause_reason(FULLSCREEN_LOCK, false)
	mock_fullscreen_closed.emit(request_id)


func _open_mock(rewarded: bool) -> void:
	_sequence += 1
	_active_id = _sequence
	_rewarded = rewarded
	GameManager.set_pause_reason(FULLSCREEN_LOCK, true)
	AudioManager.set_mute_reason(FULLSCREEN_LOCK, true)
	mock_fullscreen_requested.emit(_active_id, rewarded)
