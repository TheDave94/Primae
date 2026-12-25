#!/bin/sh
# forge_ci_verdict_bridge.sh — carry the GitHub Actions verdict onto the forge.
#
# USAGE
#   scripts/forge_ci_verdict_bridge.sh              plan every branch, write nothing
#   scripts/forge_ci_verdict_bridge.sh --go         write
#   scripts/forge_ci_verdict_bridge.sh --go main    write, one branch only
#   scripts/forge_ci_verdict_bridge.sh --self-test  prove both verdicts
#
# ---------------------------------------------------------------- why PULL
#
# Forgejo is this repository's origin and the only place a pull request is
# opened, reviewed or merged; GitHub carries a push mirror and runs CI. The
# gap being closed here is that nothing carried GitHub's verdict back.
#
# THE OBVIOUS DESIGN CANNOT WORK, AND THAT IS MEASURED, NOT ASSUMED. Having
# GitHub Actions POST the status to the forge was tried and shipped, and it
# never delivered. From a GitHub-hosted runner the connection never completes:
#
#   curl: (28) Failed to connect to git.flamingistan.com port 443 after
#   133601 ms: Couldn't connect to server
#
# Two attempts each burned ~134 s inside TCP connect and the job was then
# killed by its own timeout, which GitHub reports as `cancelled` — so an
# otherwise-green run read as cancelled, which is worse than no bridge at all.
# An 8-node external probe (check-host.net) splits cleanly along geography:
#
#   ch2 CH, it2 IT, nl1 NL, pt1 PT, uk1 UK   -> 403 Forbidden (the forge answered)
#   us3 US, br1 BR, ir7 IR, ca1 CA           -> Connection timed out
#
# BOTH HALVES OF THAT SPLIT ARE DOCUMENTED POLICY, NOT A FAULT, and naming their
# source closed a question this seat had left open. homelab-ops
# `docs/systems/edge.md:8` — "pf: igb0 :80/:443 only from <GEO_ALLOW_EU> (~25 EU
# countries). Rules SILENT — read pf counters, never filterlog." That is the
# TIMEOUT: a US source is dropped at pf before any later layer sees it. The same
# document's layer 3 (`edge.md:15`) is the 403 — "http-request deny unless
# <local-src>||<host-exemption>" — an EU probe is not an estate source, so
# HAProxy answers it and refuses. Measurement and policy line up exactly.
#
# Opening the forge to GitHub therefore means editing GEO_ALLOW_EU: widening a
# deliberate country policy so that a home service answers a public cloud, and
# breaking SILENTLY later when those ranges drift — because a stale allowlist
# looks exactly like a working bridge. So the verdict is PULLED from inside the
# network instead of PUSHED from outside it.
#
# WHY NO SHA MAPPING IS NEEDED. A push mirror copies commits verbatim, so the
# forge's commit and GitHub's commit are the SAME object. MEASURED 2026-10-15:
# forge main == github main == 72c8a02cf8b24a75e0ec0c29949d99a4b4049daf.
#
# WHAT IT DOES, per branch of the forge repository:
#   1. read the branch head SHA from the forge
#   2. read GitHub's check-runs for that same SHA
#   3. skip unless the set is non-empty, completely listed AND fully completed
#   4. collapse it to a single success/failure
#   5. write ONE commit status, and only when the value actually changed
#
# IT IS A REPORT, NEVER A GATE. The status main's branch protection requires is
# `tier-gate` (MEASURED 2026-12-23, #195), not this context, so nothing posted
# here can block a merge, and making it required is a separate deliberate act on the forge. The exit code
# reports whether this SCRIPT worked, never whether CI passed.
#
# IT WARNS INSTEAD OF FAILING. A delivery failure must not redden anything, so
# the scheduled caller wraps it and a missing credential exits 0 with a
# `::warning`. That is the same shape the removed push reporter had, and it is
# deliberate: a bridge that reports and cannot deliver must stay quiet.
#
# POSIX sh. Requires: curl, jq, git (for the keychain lookup).
#
# TOKENS, never printed:
#   FORGE_TOKEN      or FORGE_TOKEN_FILE   (explicit override, either wins)
#   GH_TOKEN         or GH_TOKEN_FILE      (default: `gh auth token`)
#
#   DEFAULT (neither set): the forge credential is resolved from the macOS
#   keychain as the NON-ADMIN service account `push-security`, exactly the way
#   git resolves it for `origin` — `git credential fill` for <host from
#   FORGE_BASE>. Least privilege, and no secret is copied to a file.
#
#   THAT LOOKUP IS BOUNDED (CRED_MAX, default 10 s). A credential helper that
#   waits for a touchid prompt, a keychain that never answers, or a stale lock
#   used to hang this script — and it runs from launchd every 15 min, where a
#   silent hang is indistinguishable from a healthy unit. A timeout is now a
#   FATAL on stderr (the runner appends stderr to $BRIDGE_LOG) with rc 70.
#
#   AUTH HEADERS NEVER GO IN ARGV. `-H "Authorization: …"` is readable by any
#   process through `ps`; the token is written to a 0600 temp file and passed
#   as `curl -H @file` (curl >= 7.55), removed by an EXIT trap.
#
#   IT WAS NOT ALWAYS SO, AND THE OLD DEFAULT WAS MISNAMED. Until 2026-10-16
#   this fell back to `~/.config/forgejo/push-security.token` — a file whose
#   NAME says push-security but whose TOKEN authenticates as David (id 1,
#   is_admin=true), measured by self-identity (`GET /api/v1/user`). So the
#   bridge held an ADMIN credential, and rotating push-security would NOT have
#   broken it while rotating David's would have, silently. It now posts as
#   push-security (id 5, non-admin, `write` on David/Primae), which is all a
#   status POST needs.
#
# ENVIRONMENT
#   FORGE_BASE  default https://git.flamingistan.com/api/v1   (include /api/v1)
#   FORGE_REPO  default David/Primae
#   GH_REPO     default TheDave94/Primae
#   CONTEXT     default ci/github-actions
#   CRED_MAX    default 10   seconds `git credential fill` may take before it
#                            is killed and reported as FATAL

set -eu

TOKEN=SELFTEST_REACHABLE

GH_REPO="${GH_REPO:-TheDave94/Primae}"
GH_API="${GH_API:-https://api.github.com}"
GH_WEB="${GH_WEB:-https://github.com}"
FORGE_REPO="${FORGE_REPO:-David/Primae}"
FORGE_BASE="${FORGE_BASE:-https://git.flamingistan.com/api/v1}"
CONTEXT="${CONTEXT:-ci/github-actions}"
FORGE_TOKEN_FILE="${FORGE_TOKEN_FILE:-}"
FORGE_HOST="${FORGE_HOST:-$(printf '%s' "$FORGE_BASE" | sed -E 's#^https?://([^/]+).*#\1#')}"
GH_TOKEN_FILE="${GH_TOKEN_FILE:-}"
TMP="${TMPDIR:-/tmp}"
NET_MAX="${NET_MAX:-25}"
CRED_MAX="${CRED_MAX:-10}"
case "$CRED_MAX" in ''|*[!0-9]*) CRED_MAX=10 ;; esac

log() { printf '%s\n' "$*"; }
warn() { printf '%s\n' "$*" >&2; }
die() { printf 'FATAL: %s\n' "$*" >&2; exit 70; }

# ------------------------------------------------------- the credential, bounded
#
# Prints the password for $1/$2 and nothing else. `git credential fill` is run
# in the background behind a watchdog, because a credential helper that never
# answers would otherwise hang this poller — and this poller is a launchd job,
# so a hang is SILENT and reads exactly like a healthy unit. On timeout the
# helper's process is killed, the failure is printed to stderr (the runner
# appends stderr to $BRIDGE_LOG) and this returns non-zero. Nothing is written
# to a file that outlives the call.
credential_password() { # $1 = host, $2 = username
	_req="$TMP/forge_cred_req.$$"
	_out="$TMP/forge_cred_out.$$"
	_late="$TMP/forge_cred_timeout.$$"
	rm -f "$_req" "$_out" "$_late"
	( umask 077; printf 'protocol=https\nhost=%s\nusername=%s\n\n' "$1" "$2" > "$_req" ) \
		|| { warn "FATAL: cannot write $_req"; return 1; }
	GIT_TERMINAL_PROMPT=0 git credential fill <"$_req" >"$_out" 2>/dev/null &
	_pid=$!
	# stdin/stdout/stderr away from the caller: a killed watchdog must not
	# keep a pipe open (which would make a captured run look hung).
	# The watchdog runs its sleep as a child it can kill: killing only the
	# subshell would orphan `sleep $CRED_MAX` for the rest of its interval.
	( trap 'kill "${_sl:-}" 2>/dev/null; exit 0' TERM
	  sleep "$CRED_MAX" & _sl=$!
	  wait "$_sl"; : > "$_late"; kill "$_pid" 2>/dev/null ) >/dev/null 2>&1 &
	_watch=$!
	if wait "$_pid"; then _rc=0; else _rc=$?; fi
	kill "$_watch" 2>/dev/null || true
	wait "$_watch" 2>/dev/null || true
	if [ "$_rc" -ne 0 ] && [ -f "$_late" ]; then
		rm -f "$_req" "$_out" "$_late"
		warn "FATAL: git credential fill for $1 did not answer within ${CRED_MAX}s — killed it; a hung credential helper must not hang this job"
		return 2
	fi
	rm -f "$_req" "$_late"
	if [ "$_rc" -ne 0 ]; then
		rm -f "$_out"
		return 1
	fi
	sed -n 's/^password=//p' "$_out"
	rm -f "$_out"
	return 0
}

# ------------------------------------------------------- the collapse, alone
#
# Split out from the network code so --self-test can drive it directly. It
# prints "<state> <total> <bad> <pending>" and nothing else.
#
# FORGEJO DOES NOT VALIDATE `state`. MEASURED 2026-10-15: posting state
# "banana" returned HTTP 201 and stored the row, so a misspelling here is
# accepted silently and renders as an unknown marker rather than an error. The
# only two strings this may emit are `success` and `failure`.
#
# `skipped` and `neutral` ARE NOT FAILURES. A job that never ran, or that ran
# advisory-only, made no claim about this commit.
collapse() { # $1 = path to a check-runs document
	_total=$(jq -r '.total_count // 0' "$1")
	if [ "$_total" -eq 0 ]; then
		printf 'empty 0 0 0\n'
		return 0
	fi
	# ONE PAGE IS READ (per_page=100, GitHub's cap), and total_count counts ALL
	# runs. If the page holds fewer, a red run may sit on the next one, and a
	# verdict from this page could be a false green: no verdict then.
	_have=$(jq -r '.check_runs | length' "$1")
	if [ "$_have" -lt "$_total" ]; then
		printf 'incomplete %s 0 %s\n' "$_total" "$((_total - _have))"
		return 0
	fi
	_pending=$(jq -r '[.check_runs[] | select(.status != "completed")] | length' "$1")
	if [ "$_pending" -ne 0 ]; then
		printf 'pending %s 0 %s\n' "$_total" "$_pending"
		return 0
	fi
	_bad=$(jq -r '[.check_runs[]
		| select(.conclusion == "failure"
			or .conclusion == "cancelled"
			or .conclusion == "timed_out"
			or .conclusion == "startup_failure"
			or .conclusion == "action_required"
			or .conclusion == "stale")] | length' "$1")
	if [ "$_bad" -eq 0 ]; then
		printf 'success %s 0 0\n' "$_total"
	else
		printf 'failure %s %s 0\n' "$_total" "$_bad"
	fi
}

# ---------------------------------------------------------------- self-test
#
# Drives BOTH verdicts. A collapse that has only ever been seen to return
# `success` asserts nothing: the failure arm is the one that decides whether a
# red build can ever reach the forge, so it is driven here against fixtures
# that carry the defect.
self_test() {
	_d=$(mktemp -d "${TMPDIR:-/tmp}/verdict-selftest.XXXXXX")
	_pass=0
	_fail=0

	# $1 label, $2 wanted state, $3 wanted total, $4 wanted bad, $5 fixture
	st() {
		printf '%s' "$5" > "$_d/f.json"
		_got=$(collapse "$_d/f.json")
		if [ "$_got" = "$2 $3 $4 0" ]; then
			_pass=$((_pass + 1))
			echo "  pass  $1 -> $_got"
		else
			_fail=$((_fail + 1))
			echo "  FAIL  $1 -> wanted '$2 $3 $4 0', got '$_got'"
		fi
	}

	echo "forge_ci_verdict_bridge.sh --self-test"
	st "three green" success 3 0 \
		'{"total_count":3,"check_runs":[{"status":"completed","conclusion":"success"},{"status":"completed","conclusion":"success"},{"status":"completed","conclusion":"skipped"}]}'
	st "one failure among three" failure 3 1 \
		'{"total_count":3,"check_runs":[{"status":"completed","conclusion":"success"},{"status":"completed","conclusion":"failure"},{"status":"completed","conclusion":"success"}]}'
	st "one cancelled" failure 2 1 \
		'{"total_count":2,"check_runs":[{"status":"completed","conclusion":"cancelled"},{"status":"completed","conclusion":"success"}]}'
	st "one timed_out" failure 2 1 \
		'{"total_count":2,"check_runs":[{"status":"completed","conclusion":"timed_out"},{"status":"completed","conclusion":"success"}]}'
	st "one startup_failure" failure 2 1 \
		'{"total_count":2,"check_runs":[{"status":"completed","conclusion":"startup_failure"},{"status":"completed","conclusion":"success"}]}'
	st "neutral is not a failure" success 2 0 \
		'{"total_count":2,"check_runs":[{"status":"completed","conclusion":"neutral"},{"status":"completed","conclusion":"success"}]}'
	st "no check-runs at all" empty 0 0 \
		'{"total_count":0,"check_runs":[]}'

	# The pending arm prints a different shape, so it is driven directly.
	_p() {
		printf '%s' "$3" > "$_d/f.json"
		_got=$(collapse "$_d/f.json" | cut -d' ' -f1)
		if [ "$_got" = "$2" ]; then
			_pass=$((_pass + 1))
			echo "  pass  $1 -> $_got"
		else
			_fail=$((_fail + 1))
			echo "  FAIL  $1 -> wanted '$2', got '$_got'"
		fi
	}
	_p "still running is not a verdict" pending \
		'{"total_count":2,"check_runs":[{"status":"in_progress","conclusion":null},{"status":"completed","conclusion":"success"}]}'
	_p "queued is not a verdict" pending \
		'{"total_count":2,"check_runs":[{"status":"queued","conclusion":null},{"status":"completed","conclusion":"success"}]}'

	_p "a page short of total_count is not a verdict" incomplete \
		'{"total_count":3,"check_runs":[{"status":"completed","conclusion":"success"},{"status":"completed","conclusion":"success"}]}'

	echo "  fixtures: $_d (kept deliberately)"
	if [ "$_fail" -eq 0 ]; then
		echo "SELF-TEST: PASS — $_pass/$_pass"
		return 0
	fi
	echo "SELF-TEST: FAIL — $_fail of $((_pass + _fail))"
	return 1
}

# ---------------------------------------------------------------- arguments
#
# The dispatch sits ABOVE the catch-all: a `--self-test` that a catch-all
# reaches first is a guard whose branch never runs, whatever the source says.
SELF_TEST=0
MODE=plan
ONLY_BRANCH=''
while [ $# -gt 0 ]; do
	case "$1" in
		--self-test) SELF_TEST=1 ;;
		--plan) MODE=plan ;;
		--go) MODE=go ;;
		-h|--help) sed -n '3,7p' "$0"; exit 0 ;;
		-*) warn "FATAL: unknown option '$1'"; exit 64 ;;
		*) ONLY_BRANCH="$1" ;;
	esac
	shift
done

if [ "$SELF_TEST" -eq 1 ]; then
	# The probe answer, as the FIRST act inside the branch. Reaching this line
	# is what the unwired-guard scan asserts; answering anything slower would
	# make every CI run pay for it.
	if [ "${GUARD_SELFTEST_PROBE:-0}" = "1" ]; then
		echo "$TOKEN"
		exit 0
	fi
	command -v jq >/dev/null 2>&1 || { warn "FATAL: jq is required"; exit 3; }
	set +e
	self_test
	_rc=$?
	set -e
	exit "$_rc"
fi

# ----------------------------------------------------- preconditions (live)
for _c in curl jq; do
	command -v "$_c" >/dev/null 2>&1 || die "'$_c' is not on PATH"
done
[ -n "$FORGE_REPO" ] || die "FORGE_REPO is empty"
[ -n "$GH_REPO" ] || die "GH_REPO is empty"

# EXIT is the ONE place cleanup happens (idempotent: rm -f only). HUP/INT/TERM
# must not merely clean up: a handler that returns lets the script CARRY ON — with its header files already
# gone — so a `launchctl bootout` TERM would not stop the poller. They exit with
# the shell's own 128+signal codes, which fires the EXIT trap.
FORGE_HDR="$TMP/forge_auth.$$"
GH_HDR="$TMP/gh_auth.$$"
# Unpredictable, 0600 scratch files (mktemp) instead of fixed names in a
# shared temp dir; removed by the EXIT trap below.
CR_JSON=$(mktemp "$TMP/forge_verdict_checkruns.XXXXXX") || exit 1
POST_JSON=$(mktemp "$TMP/forge_verdict_post.XXXXXX") || exit 1
trap 'rm -f "$FORGE_HDR" "$GH_HDR" "$CR_JSON" "$POST_JSON" "$TMP/forge_cred_req.$$" "$TMP/forge_cred_out.$$" "$TMP/forge_cred_timeout.$$"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

FORGE_TOKEN_V=''
if [ -n "${FORGE_TOKEN:-}" ]; then
	FORGE_TOKEN_V="$FORGE_TOKEN"
elif [ -n "${FORGE_TOKEN_FILE}" ] && [ -r "$FORGE_TOKEN_FILE" ]; then
	FORGE_TOKEN_V=$(cat "$FORGE_TOKEN_FILE")
elif [ -z "${FORGE_TOKEN_FILE}" ]; then
	# DEFAULT, LEAST PRIVILEGE: the non-admin `push-security` credential, read
	# from the keychain the same way git reads it for origin. No file, no copy,
	# nothing to go stale. GIT_TERMINAL_PROMPT=0 so a missing entry returns
	# empty instead of hanging on a prompt; CRED_MAX bounds the helper itself.
	if FORGE_TOKEN_V=$(credential_password "$FORGE_HOST" push-security); then :; else
		_crc=$?
		if [ "$_crc" -eq 2 ]; then
			die "git credential fill for $FORGE_HOST (user push-security) timed out after ${CRED_MAX}s — see the FATAL line above; refusing to hang the scheduled job"
		fi
		die "git credential fill for $FORGE_HOST (user push-security) exited non-zero (no usable 'push-security' keychain entry?) — refusing to run without a credential"
	fi
fi
[ -n "$FORGE_TOKEN_V" ] || die "no forge token (set FORGE_TOKEN/FORGE_TOKEN_FILE, or make the keychain 'push-security' entry readable for $FORGE_HOST)"

GH_TOKEN_V=''
if [ -n "${GH_TOKEN:-}" ]; then
	GH_TOKEN_V="$GH_TOKEN"
elif [ -n "$GH_TOKEN_FILE" ] && [ -r "$GH_TOKEN_FILE" ]; then
	GH_TOKEN_V=$(cat "$GH_TOKEN_FILE")
elif command -v gh >/dev/null 2>&1; then
	GH_TOKEN_V=$(gh auth token 2>/dev/null || true)
fi
[ -n "$GH_TOKEN_V" ] || die "no GitHub token (set GH_TOKEN, or authenticate gh)"

# ------------------------------------------------------- auth headers, off argv
#
# `curl -H "Authorization: …"` puts the secret in the process's argv, which any
# local process can read with `ps`. curl >= 7.55 reads headers from a file with
# `-H @path`; both files are 0600 and removed by the trap on every exit path,
# including `die` (which exits 70).
umask 077
( umask 077; printf 'Authorization: token %s\n' "$FORGE_TOKEN_V" > "$FORGE_HDR" ) \
	|| die "cannot write the forge auth header file $FORGE_HDR"
( umask 077; printf 'Authorization: Bearer %s\nAccept: application/vnd.github+json\nX-GitHub-Api-Version: 2022-11-28\n' "$GH_TOKEN_V" > "$GH_HDR" ) \
	|| die "cannot write the GitHub auth header file $GH_HDR"
chmod 600 "$FORGE_HDR" "$GH_HDR" 2>/dev/null || true

forge_get() { curl -sS -m "$NET_MAX" -H "@$FORGE_HDR" "$FORGE_BASE$1"; }
gh_get() { curl -sS -m "$NET_MAX" -H "@$GH_HDR" "$GH_API$1"; }

log "forge  : $FORGE_BASE/repos/$FORGE_REPO"
forge_get "/repos/$FORGE_REPO" | jq -e -r '.full_name' >/dev/null 2>&1 \
	|| die "cannot read $FORGE_REPO on the forge (token scope or reachability)"
log "github : $GH_API/repos/$GH_REPO"
gh_get "/repos/$GH_REPO" | jq -e -r '.full_name' >/dev/null 2>&1 \
	|| die "cannot read $GH_REPO on GitHub (token scope)"
log "verdict: reading GitHub check-runs directly (no SHA mapping - the mirror shares objects)"
log "mode   : $MODE   context: $CONTEXT"
log ''

# -------------------------------------------------------- branch heads
if [ -n "$ONLY_BRANCH" ]; then
	PAIRS=$(forge_get "/repos/$FORGE_REPO/branches/$ONLY_BRANCH" 2>/dev/null \
		| jq -r 'select(.name != null) | "\(.name) \(.commit.id)"' 2>/dev/null || true)
else
	PAIRS=$(forge_get "/repos/$FORGE_REPO/branches?limit=50" 2>/dev/null \
		| jq -r '.[]? | "\(.name) \(.commit.id)"' 2>/dev/null || true)
fi
[ -n "$PAIRS" ] || die "no branches read from the forge"

FAILED=0
# A here-doc, not a pipe: a pipe would run this loop in a subshell and swallow
# FAILED, so a failed POST would still exit 0.
while read -r BR SHA; do
	[ -n "${BR:-}" ] || continue
	[ -n "${SHA:-}" ] || { log "$BR: no head sha"; continue; }
	SHA8=$(printf '%s' "$SHA" | cut -c1-8)

	CR=$(gh_get "/repos/$GH_REPO/commits/$SHA/check-runs?per_page=100" 2>/dev/null || true)
	if [ -z "$CR" ] || ! printf '%s' "$CR" | jq -e -r '.total_count' >/dev/null 2>&1; then
		log "$BR  $SHA8  skip: GitHub check-runs unreadable"
		continue
	fi
	printf '%s' "$CR" > "$CR_JSON"

	# shellcheck disable=SC2046
	set -- $(collapse "$CR_JSON")
	STATE=$1
	TOTAL=$2
	BAD=$3

	case "$STATE" in
		empty)
			log "$BR  $SHA8  skip: no check-runs (CI never ran for this commit)"
			continue ;;
		pending)
			log "$BR  $SHA8  skip: CI still running"
			continue ;;
		incomplete)
			warn "$BR  $SHA8  skip: GitHub lists $TOTAL check-runs and one page did not hold them all - no verdict posted"
			continue ;;
		success) DESC="$TOTAL/$TOTAL check runs succeeded" ;;
		failure) DESC="$BAD of $TOTAL check runs did not succeed" ;;
		*) die "internal: collapse returned '$STATE'" ;;
	esac

	# Idempotence. Forgejo keeps every row, so re-posting an unchanged verdict
	# every ten minutes would bury the history in duplicates. Only the newest
	# row per context decides the combined state, so this compares against it.
	CUR=$(forge_get "/repos/$FORGE_REPO/commits/$SHA/statuses" 2>/dev/null \
		| jq -r --arg c "$CONTEXT" \
			'[.[]? | select(.context == $c)] | sort_by(.id) | last
			 | if . == null then "none|none" else (.status + "|" + .description) end' \
			2>/dev/null || printf 'none|none')
	if [ "$CUR" = "$STATE|$DESC" ]; then
		log "$BR  $SHA8  unchanged ($STATE) - nothing to do"
		continue
	fi

	TARGET="$GH_WEB/$GH_REPO/commit/$SHA/checks"
	if [ "$MODE" = plan ]; then
		log "$BR  $SHA8  PLAN  $STATE  \"$DESC\"   (currently: $CUR)"
		continue
	fi

	HTTP=$(curl -sS -m "$NET_MAX" -o "$POST_JSON" -w '%{http_code}' \
		-X POST "$FORGE_BASE/repos/$FORGE_REPO/statuses/$SHA" \
		-H "@$FORGE_HDR" \
		-H 'Content-Type: application/json' \
		--data "{\"state\":\"$STATE\",\"context\":\"$CONTEXT\",\"description\":\"$DESC\",\"target_url\":\"$TARGET\"}" \
		2>/dev/null || printf '000')
	case "$HTTP" in
		2??) log "$BR  $SHA8  POSTED  $STATE  \"$DESC\"" ;;
		*)
			log "$BR  $SHA8  FAILED  HTTP $HTTP $(head -c 200 "$POST_JSON" 2>/dev/null)"
			FAILED=1 ;;
	esac
done <<EOF
$PAIRS
EOF

if [ "$MODE" = plan ]; then
	log ''
	log 'plan only - nothing was written. re-run with --go to post.'
fi
exit "$FAILED"
