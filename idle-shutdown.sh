#!/bin/bash
# idle-shutdown.sh v1.0.0
# Shuts the machine down after a period of inactivity.
# Idle = no keyboard activity on any logged-in terminal AND low CPU load.
#
# Overrides (env vars):
#   IDLE_LIMIT  seconds of idleness before shutdown (default 7200 = 2 hours)
#   LOAD_MAX    1-min load average above which the system counts as busy (default 0.5)
#   DRY_RUN     if set, prints instead of shutting down

IDLE_LIMIT=${IDLE_LIMIT:-7200}   # seconds (2 hours)
LOAD_MAX=${LOAD_MAX:-0.5}
STATE=/run/idle-since
now=$(date +%s)
active=0

# Terminal with keyboard activity within IDLE_LIMIT?
for tty in $(who | awk '{print $2}'); do
  [ -e "/dev/$tty" ] || continue
  last=$(stat -c %X "/dev/$tty")
  [ $(( now - last )) -lt "$IDLE_LIMIT" ] && active=1
done

# CPU busy?
awk -v m="$LOAD_MAX" '{exit !($1 > m)}' /proc/loadavg && active=1

if [ "$active" -eq 1 ]; then
  echo "$now" > "$STATE"; exit 0
fi

[ -f "$STATE" ] || echo "$now" > "$STATE"
if [ $(( now - $(cat "$STATE") )) -ge "$IDLE_LIMIT" ]; then
  if [ -n "$DRY_RUN" ]; then echo "WOULD SHUT DOWN NOW"; else /sbin/shutdown -h now "Auto shutdown: idle"; fi
fi
