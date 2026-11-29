extends Node

## A Scene Manager
##
## Composer aims to replace the current scene with a new scene, while granting
## the option to have a loading screen and the transfer of data between scenes.

## Emitted when Composer has been fully initialised, alongside with its timer.
signal finished_initialising()

## Emitted when provided scene has been invalid (may not exist or path is invalid).
signal invalid_scene(path: String)

## Emitted when ResourceLoader failed to load the scene.
signal failed_loading(path: String)

## Emitted every 0.1s during loading to provide progress for loading bars.
signal updated_loading(path: String, progress: int)

## Emitted when the scene has finished loading.
signal finished_loading(scene: Node)

## Use with loading screens, for scene activation (i.e making scene visible or activating certain game logic).
@warning_ignore("unused_signal")
signal loading_activated()

## Tracks if composer finished initializing; i.e when its ready to use.
var has_initialized: bool = false:
	set(val):
		has_initialized = val
		if has_initialized:
			finished_initialising.emit()

## Enables or disables the use of subthreads when loading scenes,
## refer to [method ResourceLoader.load_threaded_request] for detail.
var is_using_subthreads: bool = false
## Sets the cache mode of loaded scenes,
## refer to [method ResourceLoader.load_threaded_request] for detail.
var cache_mode: ResourceLoader.CacheMode = ResourceLoader.CACHE_MODE_REUSE
## Unpacks the data passed in through data_to_transfer,
## by default the data is added as meta value by iterating through keys of dictionary.
## If set to false, it will just include one giant meta value with the name of "transferred_data"
var unpack_data: bool = true

## Time value for the timer responsible for checking the status of loading. Default value is 0.1s.
## This should not be changed unless absolutely necessary.
var loading_timer_delay: float = 0.1:
	set(val):
		if !has_initialized: await finished_initialising

		loading_timer_delay = val
		_loading_timer.wait_time = loading_timer_delay

## Changes the default place where Composer adds scenes (default is get_tree().root).
var root: Node

var _is_loading: bool = false
var _has_loading_screen: bool = false

var _loading_timer: Timer = null
var _current_loading_path: String = ""
var _current_load_screen: Node = null
var _current_scene: Node = null
var _pending_scene: Node = null
var _scene_to_replace: Node = null

var _current_data: Dictionary[String, Variant] = {}

func _enter_tree() -> void:
	root = get_tree().root
	_setup_timer()

## Replaces the current scene with a new scene using a path,
## can also be used for transferring data between scenes with the optional data_to_transfer
## parameter. Data will be stored as new scene metadata, named "transferred_data".
func load_scene(path_to_scene: String, data_to_transfer: Dictionary[String, Variant] = {}) -> void:
	if _is_loading: return

	if !has_initialized: await finished_initialising
	if _is_loading: return

	if !is_instance_valid(root) or !root.is_inside_tree():
		push_error("Composer root must be a valid node inside the SceneTree.")
		return

	_is_loading = true
	_current_loading_path = path_to_scene
	_current_data = data_to_transfer

	if not ResourceLoader.exists(path_to_scene):
		_finish_load_error(path_to_scene, true)
		return

	var request_error: Error = ResourceLoader.load_threaded_request(path_to_scene, "", is_using_subthreads, cache_mode)
	if request_error != OK:
		_finish_load_error(path_to_scene, false)
		return

	if not is_instance_valid(_loading_timer):
		await _setup_timer()

	if not is_instance_valid(_loading_timer):
		_finish_load_error(path_to_scene, false)
		return

	_loading_timer.start()

## Creates a loading screen using a path and adds it to the SceneTree.
## Returns an instance of it for usage with signals.
func setup_load_screen(path_to_load_screen: String) -> Node:
	if _has_loading_screen: return

	_has_loading_screen = true
	_current_load_screen = load(path_to_load_screen).instantiate()

	root.call_deferred("add_child",_current_load_screen)
	root.call_deferred("move_child",_current_load_screen, -1)

	return _current_load_screen

## Gets rid of the loading screen.
func clear_load_screen() -> void:
	_current_load_screen.queue_free()
	_current_load_screen = null
	_has_loading_screen = false

func _check_loading_status() -> void:
	var load_progress: Array = []
	var load_status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(_current_loading_path, load_progress)

	match load_status:
		ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_finish_load_error(_current_loading_path, true)
		ResourceLoader.THREAD_LOAD_FAILED:
			_finish_load_error(_current_loading_path, false)
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			updated_loading.emit(_current_loading_path, int(load_progress[0] * 100))
		ResourceLoader.THREAD_LOAD_LOADED:
			_loading_timer.stop()
			var loaded_resource: Resource = ResourceLoader.load_threaded_get(_current_loading_path)
			if not (loaded_resource is PackedScene):
				_finish_load_error(_current_loading_path, true)
				return

			_on_finished_loading((loaded_resource as PackedScene).instantiate())

func _setup_timer() -> void:
	_loading_timer = Timer.new()
	_loading_timer.name = "LoadingTimer"
	_loading_timer.wait_time = 0.1
	_loading_timer.timeout.connect(_check_loading_status)
	root.call_deferred("add_child",_loading_timer)

	await _loading_timer.ready

	if not has_initialized:
		has_initialized = true

func _on_finished_loading(scene: Node) -> void:
	if unpack_data:
		for key: String in _current_data:
			scene.set_meta(key, _current_data[key])
	else:
		scene.set_meta("transferred_data", _current_data)

	_scene_to_replace = _current_scene
	if not is_instance_valid(_scene_to_replace):
		_scene_to_replace = null
		if root == get_tree().root:
			_scene_to_replace = get_tree().current_scene

	_pending_scene = scene
	scene.tree_entered.connect(_on_scene_entered_tree.bind(scene), CONNECT_ONE_SHOT)
	root.call_deferred("add_child", scene)
	finished_loading.emit(scene)

func _on_scene_entered_tree(scene: Node) -> void:
	if scene != _pending_scene:
		return

	var previous_scene: Node = _scene_to_replace
	_current_scene = scene
	_pending_scene = null
	_scene_to_replace = null
	get_tree().current_scene = scene

	if is_instance_valid(previous_scene) and previous_scene != scene:
		previous_scene.queue_free()

	_current_loading_path = ""
	_is_loading = false
	_current_data = {}

func _finish_load_error(path: String, is_invalid: bool) -> void:
	if is_instance_valid(_loading_timer):
		_loading_timer.stop()

	_current_loading_path = ""
	_current_data = {}
	_is_loading = false

	if is_invalid:
		_on_invalid_scene(path)
		invalid_scene.emit(path)
	else:
		_on_failed_loading(path)
		failed_loading.emit(path)

func _on_invalid_scene(path: String) -> void:
	printerr("Error: Invalid resource: " + path)

func _on_failed_loading(path: String) -> void:
	printerr("Error: Failed to load resource: " + path)
