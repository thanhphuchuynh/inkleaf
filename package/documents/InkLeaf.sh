#!/bin/sh
# Name: InkLeaf
# Author: Read and learn
# Icon: /mnt/us/inkleaf/icon.png
# DontUseFBInk
# Shows InkLeaf in the Kindle library (needs sh_integration from the jailbreak hotfix).
# Run as a child, not with exec: the library may kill this script with -9, and
# KOReader must still get to restore the Kindle when it closes.
pidof reader.lua >/dev/null 2>&1 && exit 0
/mnt/us/inkleaf/start.sh </dev/null >/dev/null 2>&1 &
wait
