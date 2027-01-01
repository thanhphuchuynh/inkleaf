#!/bin/sh
# Test the touchscreen handover with a copy of the Kindle's own koreader folder (Docker).
# Usage: test_kindle.sh <koreader folder copied from the Kindle>
set -eu
here=$(cd "$(dirname "$0")" && pwd); ko=$(cd "$1" && pwd)
code=$(sed -n 's/^local kt5_set = Set { "\(...\)".*/\1/p' "$ko/frontend/device/kindle/device.lua")
run() {
docker run --rm --platform linux/arm/v7 -e DEVCODE="$code" -e BREAK="$1" -v "$ko:/ko:ro" -v "$here:/src:ro" debian:bookworm-slim sh -c '
mkdir -p /mnt/us/documents /mnt/us/inkleaf && cp -r /src/package/inkleaf/patches /mnt/us/inkleaf/ && cp -r /ko /k && cd /k && chmod +x luajit
printf "#!/bin/sh\nexec sleep 30\n" > /usr/bin/lipc-wait-event
cat > /mnt/us/inkleaf/home <<"H"
#!/bin/sh
echo shown; sleep 6
printf "files\n\n" > "$1/home.action"
echo "home closed" >> /tmp/log
echo "ok $(date +%s%3N)"
H
chmod +x /usr/bin/lipc-wait-event /mnt/us/inkleaf/home
export KO_HOME=/mnt/us/inkleaf; ulimit -c 0
timeout 60 ./luajit /src/test_kindle.lua; echo "exit $?"; ls /mnt/us/inkleaf' 2>&1
}
out=$(run ""); echo "$out"; echo "$out" | grep -q "HANDOVER PASSED"
echo "--- touchscreen cannot be opened"
out=$(run 1); echo "$out" | tail -4; echo "$out" | grep -q "exit 1" && echo "$out" | grep -q "home.loading"
echo "Kindle handover passed"
