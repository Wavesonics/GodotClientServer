class_name Clock
extends RefCounted

## The one clock the server's timing rules read, and the spacing rule they share.

## Share of an interval the server requires between the uses or hits it accepts, so network jitter
## does not drop ones the holder spaced correctly.
const SERVER_INTERVAL_SHARE := 0.8


## Seconds since the engine started.
static func now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Whether something at `now` is far enough after the last accepted one, at `last`.
static func spaced(now: float, last: float, interval: float) -> bool:
	return now - last >= SERVER_INTERVAL_SHARE * interval
