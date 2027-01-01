#!/bin/sh
set -eu
export KO_HOME=/mnt/us/inkleaf
cd "$KO_HOME"
exec 2>launch.log
if [ -f /mnt/us/koreader/ota/koreader.updated.tar ] || [ -f /mnt/us/koreader/ota/update.tar.xz ]; then
    echo 'Finish the pending KOReader update before starting InkLeaf.' >&2
    exit 1
fi
if ./index /mnt/us/documents >catalog.new; then
    if [ -f catalog ] && cmp -s catalog catalog.new; then
        rm catalog.new
    else
        mv catalog.new catalog
    fi
else
    echo 'Index failed; keeping any previous catalog.' >&2
fi
exec /mnt/us/koreader/koreader.sh --kual --asap /mnt/us/documents
