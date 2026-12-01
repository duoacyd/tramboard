#!/bin/sh
# Runs on the server from cron: pulls the newest image from ghcr.io and restarts the board only
# when the image actually changed. Only makes outgoing connections; nothing needs to reach in.
# It never runs `git pull`: code from the repo reaches the server only inside the image, so a
# push can't run anything on the host. Update this checkout by hand after reading the diff.
#
# crontab -e:
#   */5 * * * * /home/sysadmin/services/brno-tram-display/scripts/update.sh >> /home/sysadmin/services/brno-tram-display/update.log 2>&1
set -eu
PATH="/snap/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
IMAGE="ghcr.io/duoacyd/tramboard:main"
cd "$(dirname "$0")/.."

exec 9>/tmp/brno-tram-display-update.lock
flock -n 9 || exit 0

before=$(docker image inspect --format '{{.Id}}' "$IMAGE" 2>/dev/null || true)
# silent when nothing changed, so the log only records restarts and failures
if ! output=$(docker compose pull --quiet tram-display 2>&1); then
	echo "$(date -Is) pull failed:"
	echo "$output"
	exit 1
fi
after=$(docker image inspect --format '{{.Id}}' "$IMAGE")

running=$(docker inspect --format '{{.Image}}' brno-tram-display 2>/dev/null || true)
[ "$running" = "$after" ] && exit 0

echo "$(date -Is) new image ${after#sha256:}, restarting"
docker compose up -d --no-build tram-display
# only the image this board just stopped using, never anything belonging to other projects
if [ -n "$before" ] && [ "$before" != "$after" ]; then
	docker image rm "$before" >/dev/null 2>&1 || true
fi
