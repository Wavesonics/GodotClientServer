#!/usr/bin/env bash
# Runs the whole unit suite as several headless GdUnit4 processes at once and prints one combined
# summary.
# Usage: GODOT_BIN=/path/to/godot tools/test.sh [jobs]     (jobs: 1 to 8, default 4)
#        tools/test.sh --times [results.xml...] >tools/test_times.txt
#
# Each test file (test/**/*_test.gd) is one unit. The units are split into `jobs` groups balanced by
# the seconds in tools/test_times.txt, longest first; a file the times file does not list gets the
# mean and a note, and still runs. Every group runs headless. Each group gets its own TEST_PORT_OFFSET (test/test_ports.gd's default for
# the first, then ranges that overlap no other group's, no listening port, the ephemeral range or
# ports below 1024), its own user:// folder (XDG_DATA_HOME, so suites that share a user:// path cannot
# meet) and its own report folder under reports/test_sh/.
#
# The run passes only when every group exits 0 with no errors, failures or skipped cases, and every
# file listed in the times file ran exactly the number of cases listed there. One run at a time: a
# lock (TEST_SH_LOCK, default reports/test_sh.lock) makes a second one stop at once.
#
# Refreshing the times and counts after the suites change: a passing full run, then
# `tools/test.sh --times >tools/test_times.txt` (it reads that run's reports). It refuses the reports
# of a run with a crashed group or a failed, erroring or skipped case, and named reports that hold
# such cases; a run whose only fault is a case count that differs from the times file is fine. It
# lists on stderr every file whose case count it changes.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
TIMES_FILE="$ROOT/tools/test_times.txt"
# Relative to the project: gdUnit reads a report path as one under res://.
REPORTS_DIR=reports/test_sh
REPORTS="$ROOT/$REPORTS_DIR"
LOCK_FILE="${TEST_SH_LOCK:-$ROOT/reports/test_sh.lock}"
# Written when every case of a run ran and passed, removed when a run starts: --times reads only such
# a run's reports. Case counts that differ from the times file do not stop it, since --times is how
# they are refreshed.
PASSED_MARK="$REPORTS/passed"
# TestPorts' offset when TEST_PORT_OFFSET is unset (see test/test_ports.gd).
DEFAULT_OFFSET=-20000
MAX_JOBS=8

usage_error() {
	echo "test.sh: $*" >&2
	echo "Usage: GODOT_BIN=/path/to/godot tools/test.sh [jobs]   (jobs from 1 to $MAX_JOBS, default 4)" >&2
	exit 2
}

# Prints every test file under <root>/<dir>, relative to <root>, sorted.
discover_units() {
	(cd "$1" && find "$2" -name '*_test.gd' -type f | LC_ALL=C sort)
}

# unit_weights <times file> < unit lines: prints "<unit> <seconds>". A unit the times file does not
# list gets the mean of the listed times (60 when none are), with a note on stderr.
unit_weights() {
	awk '
		FILENAME == ARGV[1] { if ($0 !~ /^[[:space:]]*(#|$)/) { t[$1] = $2; sum += $2; n++ } next }
		{
			if ($1 in t) { print $1, t[$1]; next }
			mean = n ? sum / n : 60
			printf "Note: no time for %s in tools/test_times.txt; guessed %.1f s.\n", $1, mean > "/dev/stderr"
			print $1, mean
		}' "$1" -
}

# plan_groups <jobs> < "<unit> <seconds>" lines: prints "<group> <seconds> <unit>..." per group,
# numbered from 1. Longest unit first, each to the group with the least time; empty groups left out.
plan_groups() {
	sort -k2,2gr -k1,1 | awk -v jobs="$1" '
		{
			best = 1
			for (g = 2; g <= jobs; g++) if (total[g] < total[best]) best = g
			total[best] += $2
			members[best] = members[best] (members[best] == "" ? "" : " ") $1
		}
		END { for (g = 1; g <= jobs; g++) if (members[g] != "") printf "%d %.0f %s\n", g, total[g], members[g] }'
}

# Prints "<lowest> <highest>" test port before any offset: the TestPorts.at(<port>) literals under
# <dir>, with 200 above the highest for ports a test derives from one (a literal plus a tick rate).
port_span() {
	grep -rhoE --include='*.gd' 'TestPorts\.at\([0-9]+\)' "$1" | grep -oE '[0-9]+' | sort -n |
		awk 'NR == 1 { lo = $1 } { hi = $1 } END { if (NR) print lo, hi + 200; else print 32000, 36000 }'
}

# Prints the first port of the ephemeral range: from <file> when it holds two numbers, else 32768.
ephemeral_start() {
	local low high
	if [ -r "$1" ] && read -r low high <"$1" && [[ "$low" =~ ^[0-9]+$ ]] && [[ "$high" =~ ^[0-9]+$ ]]; then
		echo "$low"
	else
		echo 32768
	fi
}

# Prints the local ports of listening TCP and unconnected UDP sockets on this machine (none without ss).
listening_ports() {
	command -v ss >/dev/null || return 0
	ss -Hantu state listening state unconnected 2>/dev/null | awk '{ port = $5; sub(/.*:/, "", port); print port + 0 }'
}

# pick_offsets <count> <lowest> <highest> <ephemeral start> [listening port...]: prints <count>
# TEST_PORT_OFFSET values whose port ranges do not overlap: from the default upward, then downward from
# just below it. A range skips past any listening port and must lie from 1024 to just below the
# ephemeral range. Fails when too few ranges fit.
pick_offsets() {
	local count="$1" lo="$2" hi="$3" ephemeral="$4"
	shift 4
	awk -v count="$count" -v lo="$lo" -v hi="$hi" -v base="$DEFAULT_OFFSET" -v ports="$*" -v ephemeral="$ephemeral" '
		function floor100(x) { return x >= 0 ? int(x / 100) * 100 : -int((-x + 99) / 100) * 100 }
		function ceil100(x) { return -floor100(-x) }
		# The lowest (up) or highest (down) listening port inside the range at offset o, or 0.
		function blocker(o, up,    i, found) {
			found = 0
			for (i = 1; i <= n; i++)
				if (p[i] >= lo + o && p[i] <= hi + o && (!found || (up ? p[i] < found : p[i] > found))) found = p[i]
			return found
		}
		function pick(o) { out = out (picked++ ? " " : "") o }
		BEGIN {
			n = split(ports, p, " ")
			step = hi - lo + 1
			o = base
			while (picked < count && hi + o < ephemeral && o <= 29000) {
				if (b = blocker(o, 1)) { o = ceil100(b - lo + 1); continue }
				pick(o)
				o = ceil100(o + step)
			}
			o = floor100(base - step)
			while (picked < count && lo + o >= 1024 && o >= -30000) {
				if (b = blocker(o, 0)) { o = floor100(b - hi - 1); continue }
				pick(o)
				o = floor100(o - step)
			}
			if (picked < count) exit 1
			print out
		}'
}

# Prints "<cases> <errors> <failures> <flaky> <skipped> <orphans>" from a gdUnit log's
# "Overall Summary" line, or nothing when it has none.
parse_summary() {
	sed 's/\x1b\[[0-9;]*m//g' "$1" 2>/dev/null | grep "Overall Summary" | tail -1 |
		sed -nE 's/.*Overall Summary: *([0-9]+) test cases \| ([0-9]+) errors \| ([0-9]+) failures \| ([0-9]+) flaky \| ([0-9]+) skipped \| ([0-9]+) orphans.*/\1 \2 \3 \4 \5 \6/p'
}

# Prints "<package>/<suite> > <test>" for every test case in the JUnit reports that holds an element
# named <tag> (failure, error or skipped), once per case.
cases_with() {
	local tag="$1"
	shift
	[ $# -gt 0 ] || return 0
	awk -v tag="$tag" '
		/<testsuite / { match($0, /package="[^"]*"/); pkg = substr($0, RSTART + 9, RLENGTH - 10)
			match($0, / name="[^"]*"/); suite = substr($0, RSTART + 7, RLENGTH - 8) }
		/<testcase / { match($0, / name="[^"]*"/); name = substr($0, RSTART + 7, RLENGTH - 8); printed = 0 }
		$0 ~ "<" tag "[ >]" && !printed { print pkg "/" suite " > " name; printed = 1 }' "$@"
}

# Prints "<file> <seconds> <cases run>" per suite in the JUnit reports: its file (package/name.gd),
# its time to a tenth of a second and its cases less the skipped ones.
suites_from_reports() {
	[ $# -gt 0 ] || return 0
	awk '
		function attr(key) { return match($0, " " key "=\"[^\"]*\"") ? substr($0, RSTART + length(key) + 3, RLENGTH - length(key) - 4) : "" }
		/<testsuite / { printf "%s/%s.gd %.1f %d\n", attr("package"), attr("name"), attr("time"), attr("tests") - attr("skipped") }' "$@" |
		LC_ALL=C sort
}

# count_mismatches <times file> <root> < "<file> <seconds> <cases run>" lines: prints a line per file
# the times file lists, that exists under <root>, and did not run the listed number of cases.
count_mismatches() {
	local times_file="$1" root="$2" file secs cases
	declare -A ran=()
	while read -r file secs cases; do
		ran[$file]=$((${ran[$file]:-0} + cases))
	done
	while read -r file secs cases; do
		[[ -z "$file" || "$file" == \#* || -z "${cases:-}" ]] && continue
		[ -f "$root/$file" ] || continue
		[ "${ran[$file]:-0}" -eq "$cases" ] || echo "$file: expected $cases cases, ran ${ran[$file]:-0}"
	done <"$times_file"
	return 0
}

report_files() {
	ls "$REPORTS"/group_*/report_*/results.xml 2>/dev/null
}

print_times() {
	local files=("$@")
	if [ ${#files[@]} -eq 0 ]; then
		mapfile -t files < <(report_files)
		[ ${#files[@]} -gt 0 ] || usage_error "--times found no reports under $REPORTS; run the suite first or name results.xml files."
		if [ ! -e "$PASSED_MARK" ]; then
			echo "test.sh: the last run under $REPORTS did not pass (or has not finished); refresh the times from a run where every case passed." >&2
			exit 1
		fi
	fi
	local file
	for file in "${files[@]}"; do
		[ -r "$file" ] || usage_error "cannot read $file."
	done
	local bad
	bad="$(cases_with failure "${files[@]}"; cases_with error "${files[@]}"; cases_with skipped "${files[@]}")"
	if [ -n "$bad" ]; then
		echo "test.sh: the reports hold failed, erroring or skipped cases; refresh the times from a passing run:" >&2
		sort -u <<<"$bad" | sed 's/^/  /' >&2
		exit 1
	fi
	echo "# <test file> <seconds> <cases>, read by tools/test.sh to balance its groups and check that"
	echo "# every listed file ran all its cases. Refresh after a passing full run: tools/test.sh --times"
	local suites
	suites="$(suites_from_reports "${files[@]}")"
	count_changes "$TIMES_FILE" <<<"$suites" >&2
	printf '%s\n' "$suites"
}

# count_changes <times file> < "<file> <seconds> <cases>" lines: prints "<file>: <old> -> <new> cases"
# for every file whose count differs from the times file's, "new" or "gone" for a file only one side
# lists, so a lost case shows when the times file is refreshed.
count_changes() {
	awk '
		FILENAME == ARGV[1] { if ($0 !~ /^[[:space:]]*(#|$)/ && NF >= 3) old[$1] = $3; next }
		NF >= 3 { seen[$1] = 1; if (!($1 in old)) print $1 ": new, " $3 " cases"; else if (old[$1] != $3) print $1 ": " old[$1] " -> " $3 " cases" }
		END { for (f in old) if (!(f in seen)) print f ": gone (was " old[f] " cases)" }' "$1" - | LC_ALL=C sort
}

PIDS=()
stop_children() {
	local pid alive=()
	for pid in "${PIDS[@]}"; do
		[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && alive+=("$pid")
	done
	[ "${#alive[@]}" -eq 0 ] && return 0
	for pid in "${alive[@]}"; do
		kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
	done
	local i left
	for i in 1 2 3 4 5 6 7 8 9 10; do
		left=0
		for pid in "${alive[@]}"; do
			kill -0 "$pid" 2>/dev/null && left=1
		done
		[ "$left" -eq 0 ] && break
		sleep 0.5
	done
	for pid in "${alive[@]}"; do
		kill -KILL -- "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null
	done
	wait 2>/dev/null
	return 0
}

on_signal() {
	trap - INT TERM HUP
	echo
	echo "Stopping every test process."
	stop_children
	exit "$1"
}

# start_group <group> <offset> <units...>: starts one headless gdUnit process and sets LAST_PID. Job
# control (set -m in main) puts it in a process group of its own whose id is its pid, so stopping that
# group stops whatever it started. Not called in a subshell: the script must be the process's parent
# to wait for it.
start_group() {
	local group="$1" offset="$2"
	shift 2
	local dir="$REPORTS/group_$group" args=() unit
	mkdir -p "$dir/data"
	for unit in "$@"; do
		args+=(-a "$unit")
	done
	(
		cd "$ROOT" || exit 1
		export TEST_PORT_OFFSET="$offset" XDG_DATA_HOME="$dir/data"
		# --remote-debug to a port nothing listens on keeps Godot out of its interactive debugger.
		exec "$GODOT_BIN" --headless --path . -s -d --remote-debug tcp://127.0.0.1:0 \
			res://addons/gdUnit4/bin/GdUnitCmdTool.gd --ignoreHeadlessMode "${args[@]}" -rd "$REPORTS_DIR/group_$group"
	) >"$dir/run.log" 2>&1 </dev/null &
	LAST_PID=$!
}

# Imports the project once, so new class names are registered and the groups do not import at once.
# Fails, showing the errors, when the import fails or logs an error.
import_project() {
	local log="$REPORTS/import.log"
	echo "Importing the project."
	(cd "$ROOT" && exec "$GODOT_BIN" --headless --path . --import) >"$log" 2>&1 </dev/null &
	PIDS=($!)
	wait "${PIDS[0]}"
	local status=$?
	PIDS=()
	local errors
	errors="$(grep -E "SCRIPT ERROR|Parse Error|ERROR:" "$log")"
	if [ "$status" -ne 0 ] || [ -n "$errors" ]; then
		echo "The import failed (exit $status); see $log:" >&2
		sed 's/^/  /' <<<"${errors:-$(tail -20 "$log")}" >&2
		exit 1
	fi
}

main() {
	local jobs=4
	if [ $# -gt 0 ] && [ "$1" = "--times" ]; then
		shift
		print_times "$@"
		exit 0
	fi
	[ $# -le 1 ] || usage_error "too many arguments."
	[ $# -eq 1 ] && jobs="$1"
	[[ "$jobs" =~ ^[1-9][0-9]*$ ]] && [ "$jobs" -le "$MAX_JOBS" ] || usage_error "jobs must be a whole number from 1 to $MAX_JOBS."
	[ -n "${GODOT_BIN:-}" ] || usage_error "GODOT_BIN is not set. Export it as the path to the Godot 4.7 binary."
	[ -x "$GODOT_BIN" ] || usage_error "GODOT_BIN ($GODOT_BIN) is not an executable file."
	command -v flock >/dev/null || usage_error "needs flock (util-linux)."
	[ -r "$TIMES_FILE" ] || usage_error "cannot read $TIMES_FILE."

	mkdir -p "$(dirname "$LOCK_FILE")" "$REPORTS"
	exec 9>>"$LOCK_FILE"
	if ! flock -n 9; then
		echo "test.sh: another test run holds $LOCK_FILE; wait for it to finish." >&2
		exit 3
	fi

	local units=()
	mapfile -t units < <(discover_units "$ROOT" test)
	[ "${#units[@]}" -gt 0 ] || usage_error "no test files under $ROOT/test."
	local plan=()
	mapfile -t plan < <(printf '%s\n' "${units[@]}" | unit_weights "$TIMES_FILE" | plan_groups "$jobs")
	local offsets=() span
	span="$(port_span "$ROOT/test")"
	# shellcheck disable=SC2046,SC2086
	read -r -a offsets <<<"$(pick_offsets "${#plan[@]}" $span "$(ephemeral_start /proc/sys/net/ipv4/ip_local_port_range)" $(listening_ports))" || true
	[ "${#offsets[@]}" -ge "${#plan[@]}" ] || usage_error "not enough free port ranges for ${#plan[@]} groups; another program holds ports in them."

	trap 'on_signal 130' INT
	trap 'on_signal 143' TERM HUP
	trap stop_children EXIT
	set -m

	rm -f "$PASSED_MARK"
	find "$REPORTS" -mindepth 1 -maxdepth 1 -name 'group_*' -exec rm -rf {} +
	import_project

	local -A group_of=()
	local start
	start=$(date +%s)
	local line i=0
	for line in "${plan[@]}"; do
		local group secs rest
		read -r group secs rest <<<"$line"
		# shellcheck disable=SC2086
		start_group "$group" "${offsets[$i]}" $rest
		PIDS+=("$LAST_PID")
		group_of[$LAST_PID]=$i
		starts[i]=$(date +%s)
		members[i]="$(wc -w <<<"$rest") files"
		printf "group %d  ports %+d  about %d s  %s\n" "$group" "${offsets[$i]}" "$secs" "${members[$i]}"
		i=$((i + 1))
	done

	local remaining=${#plan[@]} done_pid status
	while [ "$remaining" -gt 0 ]; do
		wait -n -p done_pid "${PIDS[@]}"
		status=$?
		[ -n "${done_pid:-}" ] || continue
		i="${group_of[$done_pid]}"
		ends[i]=$(date +%s)
		statuses[i]=$status
		remaining=$((remaining - 1))
		echo "group $((i + 1)) finished in $((ends[i] - starts[i])) s (exit $status)"
		# wait -n would report a finished pid again if it stayed in the list.
		local running=() pid
		for pid in "${PIDS[@]}"; do
			[ "$pid" = "$done_pid" ] || running+=("$pid")
		done
		PIDS=("${running[@]}")
		done_pid=""
	done
	PIDS=()
	local wall=$(($(date +%s) - start))
	report "$wall" "${#plan[@]}"
}

starts=()
ends=()
statuses=()
members=()

# report <wall seconds> <groups>: prints the combined summary and exits with its status. Reads the
# globals starts, ends, statuses and members, and the groups' logs and reports under REPORTS.
report() {
	local wall="$1" groups="$2" i failed=0
	local total=(0 0 0 0 0 0) xmls=()
	echo
	echo "Per group:"
	for ((i = 0; i < groups; i++)); do
		local dir="$REPORTS/group_$((i + 1))" counts state xml
		counts="$(parse_summary "$dir/run.log")"
		xml="$(ls -t "$dir"/report_*/results.xml 2>/dev/null | head -1)"
		[ -n "$xml" ] && xmls+=("$xml")
		if [ -z "$counts" ]; then
			state="CRASHED (no summary; see $dir/run.log)"
			failed=1
		else
			local c=($counts) k
			for k in 0 1 2 3 4 5; do
				total[k]=$((total[k] + c[k]))
			done
			if [ "${statuses[$i]}" -ne 0 ]; then
				state="FAILED (exit ${statuses[$i]})"
				failed=1
			elif [ $((c[1] + c[2] + c[4])) -ne 0 ]; then
				state="FAILED (errors, failures or skipped cases)"
				failed=1
			else
				state="ok"
			fi
			counts="${c[0]} cases, ${c[1]} errors, ${c[2]} failures, ${c[4]} skipped, ${c[5]} orphans"
		fi
		printf "  group %d  %4d s  %s  %s  (%s)\n" $((i + 1)) $((ends[i] - starts[i])) "$state" "${counts:-}" "${members[$i]}"
	done
	echo
	printf "Overall Summary: %d test cases | %d errors | %d failures | %d flaky | %d skipped | %d orphans |\n" \
		"${total[@]}"
	echo "Wall time: $wall s over $groups groups."
	if [ "${total[4]}" -gt 0 ]; then
		echo "${total[4]} cases were skipped, so they did not run:"
		cases_with skipped "${xmls[@]}" | sed 's/^/  /'
	fi
	[ "$failed" -eq 0 ] && touch "$PASSED_MARK"
	local mismatches
	mismatches="$(suites_from_reports "${xmls[@]}" | count_mismatches "$TIMES_FILE" "$ROOT")"
	if [ -n "$mismatches" ]; then
		echo "Case counts differ from tools/test_times.txt (refresh it with tools/test.sh --times after a passing run if the change is meant):"
		sed 's/^/  /' <<<"$mismatches"
		failed=1
	fi
	if [ "$failed" -ne 0 ]; then
		local names
		names="$(cases_with failure "${xmls[@]}"; cases_with error "${xmls[@]}")"
		if [ -n "$names" ]; then
			echo "Failing tests:"
			sort -u <<<"$names" | sed 's/^/  /'
		fi
		echo "The run FAILED. Logs and reports: $REPORTS/group_<n>/"
		exit 1
	fi
	echo "Every case ran and passed."
	exit 0
}

# main runs only when the script is executed, so its functions can be sourced and called alone.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	main "$@"
fi
