class_name TestErrorLog
extends Logger

## Collects engine and script errors, and separately warnings, while installed with OS.add_logger().
## Loggers can be called from any thread.

## The engine logs this for an unreliable sync packet about a node this peer freed earlier in the
## same network poll, which a level change does to the old level's nodes: a harmless race. The same
## message also covers sync data from a peer that is not the node's authority, a real fault, so only
## no-error checks of tests that change level ignore it, never the grab suites.
const STALE_SYNC := "Ignoring sync data from non-authority or for missing node"

var _mutex := Mutex.new()
var _errors: PackedStringArray = []
var _warnings: PackedStringArray = []
var _messages: PackedStringArray = []


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_editor_notify: bool, error_type: int, _script_backtrace: Array[ScriptBacktrace]) -> void:
	var entry := "%s %s (%s:%d %s)" % [code, rationale, file, line, function]
	_mutex.lock()
	if error_type == ERROR_TYPE_WARNING:
		_warnings.append(entry)
	else:
		_errors.append(entry)
	_mutex.unlock()


func _log_message(message: String, error: bool) -> void:
	_mutex.lock()
	if error:
		_errors.append(message.strip_edges())
	else:
		_messages.append(message.strip_edges())
	_mutex.unlock()


func errors() -> PackedStringArray:
	_mutex.lock()
	var copy := _errors.duplicate()
	_mutex.unlock()
	return copy


## errors() without STALE_SYNC entries.
func errors_but_stale_sync() -> PackedStringArray:
	var result: PackedStringArray = []
	for entry: String in errors():
		if not entry.contains(STALE_SYNC):
			result.append(entry)
	return result


## Lines printed that are not errors.
func messages() -> PackedStringArray:
	_mutex.lock()
	var copy := _messages.duplicate()
	_mutex.unlock()
	return copy


func warnings() -> PackedStringArray:
	_mutex.lock()
	var copy := _warnings.duplicate()
	_mutex.unlock()
	return copy


static func start() -> TestErrorLog:
	var log := TestErrorLog.new()
	OS.add_logger(log)
	return log


func stop() -> void:
	OS.remove_logger(self)
