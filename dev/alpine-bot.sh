#!/bin/sh
# dev/alpine-bot.sh -- the bot engine built and tested with Alpine's gcc
# and musl, as the image builds it (a Mac's clang lets through warnings
# gcc -Werror stops on: maybe-uninitialized, format-truncation)
#
#   dev/alpine-bot.sh [make targets...]      (default: all tools test)
#
# Copies bot/, lsd/ and catalog/ of the working tree into a throwaway
# container (image lsd-alpine-bot, alpine:3.22 with gcc, made the first
# time) and runs `make B=/tmp/b CFLAGS=-O2 <targets>` in bot/ there:
# nothing of the Mac's build is used, nothing is written back. Exits with
# make's status.
set -eu
cd "$(dirname "$0")/.."

IMAGE=lsd-alpine-bot
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
	printf 'FROM alpine:3.22\nRUN apk add --no-cache gcc musl-dev make linux-headers\n' \
		| docker build -q -t "$IMAGE" - >/dev/null
fi
if [ $# -eq 0 ]; then set -- all tools test; fi
docker run --rm -v "$PWD:/src:ro" "$IMAGE" sh -c '
	mkdir /w && cp -r /src/bot /src/lsd /src/catalog /w/ && rm -rf /w/bot/build &&
	cd /w/bot && make B=/tmp/b CFLAGS=-O2 "$@"' sh "$@"
