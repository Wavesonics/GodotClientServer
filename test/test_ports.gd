class_name TestPorts
extends RefCounted

## Every port a test binds or connects to goes through at(), so two runs of the suite on one machine
## can use different ports: give each run its own TEST_PORT_OFFSET (tools/test.sh does, per group).
## The suites' base ports run from 32100 to 35400, inside Linux's ephemeral range (32768 to 60999 by
## default) where any program's outgoing socket can take one, so the default offset moves them below
## it.

const OFFSET_VARIABLE := "TEST_PORT_OFFSET"
const MIN_OFFSET := -30000
const MAX_OFFSET := 29000
const DEFAULT_OFFSET := -20000

static var _warned: bool = false


static func at(port: int) -> int:
	return port + offset()


## TEST_PORT_OFFSET, or DEFAULT_OFFSET when it is unset or not a whole number from MIN_OFFSET to
## MAX_OFFSET (with one warning per run for a value that is set but invalid).
static func offset() -> int:
	var raw := OS.get_environment(OFFSET_VARIABLE)
	if raw.is_valid_int() and raw.to_int() >= MIN_OFFSET and raw.to_int() <= MAX_OFFSET:
		return raw.to_int()
	if not raw.is_empty() and not _warned:
		_warned = true
		push_warning("%s=%s is not a whole number from %d to %d; using %d." % [
				OFFSET_VARIABLE, raw, MIN_OFFSET, MAX_OFFSET, DEFAULT_OFFSET])
	return DEFAULT_OFFSET
