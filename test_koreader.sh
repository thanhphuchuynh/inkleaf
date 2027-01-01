#!/bin/sh
# Run InkLeaf inside real KOReader in Docker.
# Usage: test_koreader.sh <unpacked koreader-linux-arm64 dir> <folder with at least two books> [output dir]
set -eu
here=$(cd "$(dirname "$0")" && pwd); ko=$(cd "$1" && pwd)/lib/koreader; books=$(cd "$2" && pwd)
out=${3:-$here/build/koreader-test}; rm -rf "$out"; mkdir -p "$out"; out=$(cd "$out" && pwd)
cp -R "$here/package/inkleaf/." "$out"; cp "$here/test_koreader.lua" "$out/patches/29-test.lua"
# The native screen needs a Kindle display, so stand in for it and pick the first book.
cat > "$out/home" <<'H'
#!/bin/sh
book=$(tr '\0' '\n' < "$1/catalog" | head -1)
printf 'open\n%s\n' "$book" > "$1/home.action"
H
chmod +x "$out/home"
docker run --rm --platform linux/arm64 -v "$ko:/opt/ko:ro" -v "$books:/src:ro" -v "$out:/mnt/us/inkleaf" debian:bookworm-slim sh -c '
mkdir -p /mnt/us/documents && cp -r /src/. /mnt/us/documents/ && cp -r /opt/ko /mnt/us/koreader && cd /mnt/us/koreader
find /mnt/us/documents -type f \( -name "*.epub" -o -name "*.pdf" \) -print0 | sort -z > /mnt/us/inkleaf/catalog
export KO_HOME=/mnt/us/inkleaf SDL_VIDEODRIVER=${SDL:-offscreen} EMULATE_READER_W=1072 EMULATE_READER_H=1448 LC_ALL=C.UTF-8
timeout 100 ./luajit reader.lua /mnt/us/documents; echo "KOReader exit code $?"' > "$out/run.log" 2>&1 || true
grep -E "TEST|timing|Patching failed|InkLeaf|exit code|rror|egmentation" "$out/run.log" || tail -30 "$out/run.log"
grep -q "TEST PASSED" "$out/run.log" && grep -q "exit code 0" "$out/run.log" && cat "$out/home.state"
