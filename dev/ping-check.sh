#!/bin/sh
# dev/ping-check.sh -- which of a live check's cases the server takes: a
# person stands where each says and pings its spot; the server's answer
# (lib_teamplay, teamplay_ping_debug on) and the engine's order are said
#
#   dev/ping-check.sh <gamemode> <map.vxl> "<cases>"
#
# The cases as dev/live-bots.sh takes them, ';' between them:
#   "<name> <stand x> <stand y> <spot x> <spot y> <spot z> [structure]"
# A ping is refused when something is in the way or nothing is at the
# spot (the server's raycast, which is not quite a straight line: try a
# case here before a long run; bot/tools/vxlcols' `ray` is the map's
# side of it). One server of its own (container and volume
# lsd-pingcheck-<pid>, one bot a team), removed at the end; the person
# walks to each stand and stays 90 s (a case takes that long). IMAGE as for
# dev/live-bots.sh (unset: lsd-docker:live, built from the working tree).
set -eu
cd "$(dirname "$0")/.."

if [ $# -ne 3 ] || [ ! -f "$2" ]; then
	sed -n '5,6p' "$0" >&2
	exit 2
fi
MODE=$1
MAP=$2
CASES=$3
NAME=lsd-pingcheck-$$

if [ -z "${IMAGE:-}" ]; then
	IMAGE=lsd-docker:live
	docker build -q -t "$IMAGE" . >/dev/null
fi
PORT=32990
while docker ps --format '{{.Ports}}' | grep -q ":$PORT->"; do PORT=$((PORT + 1)); done

cleanup() {
	docker rm -f "$NAME" >/dev/null 2>&1 || true
	docker volume rm "$NAME" >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 1' INT TERM          # (stopped: the EXIT trap cleans up)

docker run --rm -v "$NAME:/data" "$IMAGE" setup --defaults >/dev/null
MAPDIR=$(cd "$(dirname "$MAP")" && pwd)
docker run --rm -v "$NAME:/data" -v "$MAPDIR:/m:ro" -e MAPFILE="$(basename "$MAP")" -e MODE="$MODE" \
	--entrypoint sh "$IMAGE" -c '
	set -e
	cp "/m/$MAPFILE" /tmp/live.vxl
	lsdctl gamemode "$MODE" --yes --no-restart
	lsdctl set masterlist_enabled false --no-restart
	lsdctl bots 1 --no-restart
	lsdctl set teamplay_ping_debug true --no-restart
	lsdctl map add /tmp/live.vxl
	lsdctl set map_rotation live --no-restart' >/dev/null 2>&1
docker run -d --name "$NAME" -p "$PORT:32887/udp" -v "$NAME:/data" "$IMAGE" >/dev/null
i=0
until docker logs "$NAME" 2>&1 | grep -q "botd: bots: 0 ->"; do
	i=$((i + 1)); [ $i -lt 120 ] || { echo "ping-check: the server did not come up" >&2; exit 1; }
	sleep 1
done
echo "$CASES" | tr ';' '\n' | while read -r cname sx sy tx ty tz what; do
	[ -n "$cname" ] || continue
	what=${what:-stairs}
	g=$(docker exec "$NAME" lsdctl exec "exec local z = 62; while z > 0 and is_solid({x = $sx, y = $sy, z = z - 1}) do z = z - 1 end; log('GROUND ' .. z)" \
		</dev/null | awk '/^GROUND/{print $2}')
	before=$(docker logs "$NAME" 2>&1 | wc -l)
	dev/person/run.sh "$NAME" --name "Tester" --team 0 --at "$sx" "$sy" "$g" --look "$tx" "$ty" "$tz" \
		--say "/pingmark $tx $ty $tz Build $what here" --stay 90 </dev/null >/dev/null 2>&1 || true
	said=$(docker logs "$NAME" 2>&1 | sed -n "$((before + 1)),\$p" | grep -E 'lib_teamplay: ping|engine: order of' | tr '\n' ' ')
	echo "$cname (stand $sx $sy $g): ${said:-no answer (the person never got there?)}"
done
