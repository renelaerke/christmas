#!/bin/zsh
# Checks that the frames go on when the audio system hangs or fails (Sound.swift: AudioHub/AudioBackend).
# Runs build/JuleHygge.app with sound on, sends Santa and the plow, and prints frames per second and the sound log.
#
#   tools/lyd-haenger-test.sh [SECONDS] [FAULT]
#
# FAULT is JULE_AUDIO_FAULT: "hang=20" (the first engine start waits 20 s, as when coreaudiod hangs),
# "fail=3" (the first three starts fail), "lose=8" (8 s after starting, the engine hears that its device changed).
# Empty: the real audio system. Results in build-test/lyd-haenger[-FAULT]/. Close JuleHygge first.
cd "$(dirname "$0")/.."
secs=${1:-30}
fault=${2:-}
out=../build-test/lyd-haenger${fault:+-${fault//[=,]/-}}
if pgrep -x JuleHygge >/dev/null; then echo "JuleHygge is running: close it first" >&2; exit 1; fi
rm -rf "$out"; mkdir -p "$out"
printf 'Sound=1\nPlowSound=1\nSoundLevel=0\n' > "$out/settings.ini"
JULE_SETTINGS="$out/settings.ini" JULE_LOG="$out/log.txt" JULE_DEBUG=1 JULE_TICKS=1 JULE_AUDIO_FAULT="$fault" \
    build/JuleHygge.app/Contents/MacOS/JuleHygge --julemand --sneplov 2> "$out/stderr.txt" &
pid=$!
sleep "$secs"
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
echo "== $out (fault: ${fault:-none})"
# (the first line divides by the whole uptime, so it is left out; one line per 5 s should follow)
grep 'ticks/s' "$out/stderr.txt" | tail -n +2
grep -i -E 'sound|camera' "$out/log.txt" 2>/dev/null || true
