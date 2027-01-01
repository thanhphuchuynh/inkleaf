#!/bin/sh
# Run InkLeaf inside real KOReader in Docker.
# Usage: test_koreader.sh <unpacked koreader-linux-arm64 dir> <folder with at least two books> [output dir]
set -eu
here=$(cd "$(dirname "$0")" && pwd); ko=$(cd "$1" && pwd)/lib/koreader; books=$(cd "$2" && pwd)
out=${3:-$here/build/koreader-test}; rm -rf "$out"; mkdir -p "$out"; out=$(cd "$out" && pwd)
cp -R "$here/package/inkleaf/." "$out"; cp "$here/test_koreader.lua" "$out/patches/29-test.lua"
# The native screen needs a Kindle display, so stand in for it. MODE: open, early
# (chosen before KOReader has loaded), exit, dies, or crashed (sequential start).
cat > "$out/home" <<'H'
#!/bin/sh
book=$(tr '\0' '\n' < "$1/catalog" | head -1)
echo shown
case $MODE in early|exit) ;; *) sleep 5 ;; esac
[ $MODE = dies ] && exit 1
action=open; [ $MODE = exit ] && action=exit book=
printf '%s\n%s\n' $action "$book" > "$1/home.action.new"
mv "$1/home.action.new" "$1/home.action"
echo "ok $(date +%s%3N)"
H
mode=${MODE:-open}; [ "$mode" != crashed ] || : > "$out/home.loading"
chmod +x "$out/home"
docker run --rm -e MODE="$mode" --platform linux/arm64 -v "$ko:/opt/ko:ro" -v "$books:/src:ro" -v "$out:/mnt/us/inkleaf" debian:bookworm-slim sh -c '
mkdir -p /mnt/us/documents && cp -r /src/. /mnt/us/documents/ && cp -r /opt/ko /mnt/us/koreader && cd /mnt/us/koreader
find /mnt/us/documents -type f \( -name "*.epub" -o -name "*.pdf" \) -print0 | sort -z > /mnt/us/inkleaf/catalog
export KO_HOME=/mnt/us/inkleaf SDL_VIDEODRIVER=${SDL:-offscreen} EMULATE_READER_W=1072 EMULATE_READER_H=1448 LC_ALL=C.UTF-8
timeout 100 ./luajit reader.lua /mnt/us/documents; echo "KOReader exit code $?"' > "$out/run.log" 2>&1 || true
grep -E "TEST|timing|Patching failed|InkLeaf|exit code|rror|egmentation" "$out/run.log" || tail -30 "$out/run.log"
case $mode in
exit) ! grep -q TEST "$out/run.log" && grep -q "exit code 0" "$out/run.log" && [ ! -e "$out/home.loading" ] && exit 0; exit 1 ;;
dies) grep -q "stopped early" "$out/run.log" && grep -q "SHELF SHOWN" "$out/run.log"; exit ;;
esac
grep -q "TEST PASSED" "$out/run.log" && grep -q "exit code 0" "$out/run.log" && cat "$out/home.state"
