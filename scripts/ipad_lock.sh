#!/bin/sh
# ipad_lock.sh - the study iPad's device lock, in the estate's common form.
#
# Rulings: s921, 2026-11-30 (the lock is the bare-UDID directory in
# /Users/musicbox/repos/device-locks, made with mkdir); s2625, 2026-12-23 (the owner file
# holds exactly the proviant lane's four lines, a lock is never taken over by age, and a
# take also refuses while <device>-<udid>.lock exists):
#   owner=<lane or seat>
#   purpose=<one line>
#   claimed=<UTC, 2026-12-23T12:00:00Z>
#   pid=<process id of the run, or none>
# Some lanes' tools spell the lock ipad-<udid>.lock. A take refuses while EITHER name
# exists, and looks at the second name again after its mkdir. So a tool on either
# spelling and this one cannot hold the iPad together, provided the other tool also
# checks both names again after its own mkdir.
#
#   sh ipad_lock.sh name                      print the lock path
#   sh ipad_lock.sh take    <lane> <purpose>  one attempt; 0 = held, 75 = held by somebody
#   sh ipad_lock.sh release <lane>            only the owner; 0 = released, 75 = not yours
#   sh ipad_lock.sh owner                     the owner= value of the current lock, or nothing
#   sh ipad_lock.sh purpose                   the purpose= value, or nothing
#   sh ipad_lock.sh status                    one line: FREE, or HELD and by whom
#
# RULES
#  - A held lock stays held, however old it is: nothing here takes a lock over by age.
#  - Nothing here removes a lock it does not own, under either name.
#  - The lane is written as owner=primae:<lane>, so other lanes can see whose it is.
#  - The pid is `none`: the Primae tools run in agent shell calls, which do not live as
#    long as the device run.
#  - A take whose owner file could not be written is not a take: the directory is removed
#    again and the exit is 73.
#  - A lock without an owner line (a take killed in between) is cleared by hand, after
#    checking that no device run is live.
#
# Exit: 0 done, 2 usage, 73 cannot write or cannot clear the lock, 75 held by somebody else.
# Overrides for the fixture: IPAD_LOCK_DIR, IPAD_UDID.

set -u

DIR=${IPAD_LOCK_DIR:-/Users/musicbox/repos/device-locks}
UDID=${IPAD_UDID:-00008103-000E60311AE8801E}
LOCK=$DIR/$UDID
ALT=$DIR/ipad-$UDID.lock

usage() { sed -n 's/^#   sh /usage: sh /p' "$0" >&2; exit 2; }
one_line() { printf '%s' "$1" | tr '\n\r' '  '; }
field() { [ -f "$LOCK/owner" ] && sed -n "s/^$1=//p" "$LOCK/owner" | head -1; }

held_by_other_name() {
  [ -e "$ALT" ] || return 1
  echo "REFUSED: the iPad is locked under the other name $ALT: $(head -1 "$ALT/owner" 2>/dev/null || echo 'no owner file')" >&2
  return 0
}

cmd=${1:-}
case $cmd in
  name) echo "$LOCK" ;;
  owner) field owner || true ;;
  purpose) field purpose || true ;;
  status)
    if [ -e "$LOCK" ]; then echo "HELD $LOCK: $(cat "$LOCK/owner" 2>/dev/null | tr '\n' ' ')"
    elif [ -e "$ALT" ]; then echo "HELD $ALT (other name): $(cat "$ALT/owner" 2>/dev/null | tr '\n' ' ')"
    else echo "FREE $LOCK"; fi ;;
  take)
    [ $# -eq 3 ] && [ -n "$2" ] && [ -n "$3" ] || usage
    me="primae:$(one_line "$2")"; why=$(one_line "$3")
    held_by_other_name && exit 75
    [ -d "$DIR" ] && [ -w "$DIR" ] || { echo "REFUSED: cannot write $DIR; nothing is held" >&2; exit 73; }
    if ! mkdir "$LOCK" 2>/dev/null; then
      echo "REFUSED: $LOCK is held: $(cat "$LOCK/owner" 2>/dev/null | tr '\n' ' ')" >&2; exit 75
    fi
    # A tool on the other name may have made it between the check and the mkdir.
    if held_by_other_name; then rmdir "$LOCK"; exit 75; fi
    if ! printf 'owner=%s\npurpose=%s\nclaimed=%s\npid=none\n' "$me" "$why" \
        "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$LOCK/owner"; then
      rm -f "$LOCK/owner"; rmdir "$LOCK" 2>/dev/null
      echo "REFUSED: could not write $LOCK/owner; nothing is held" >&2; exit 73
    fi
    echo "TAKEN $LOCK by $me" ;;
  release)
    [ $# -eq 2 ] && [ -n "$2" ] || usage
    me="primae:$(one_line "$2")"
    if [ "$(field owner)" = "$me" ]; then
      [ "$(ls -A "$LOCK")" = owner ] || { echo "NOT released: $LOCK holds other files: $(ls -A "$LOCK" | tr '\n' ' ')" >&2; exit 73; }
      rm -f "$LOCK/owner" && rmdir "$LOCK" && echo "RELEASED $LOCK by $me"
    else
      echo "NOT released: $LOCK owner is: $(field owner || true)" >&2; exit 75
    fi ;;
  *) usage ;;
esac
