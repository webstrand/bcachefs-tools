#!/bin/sh
# Turning nocow off on an encrypted filesystem makes the file unreadable.
# Formats the device given, destroying what's on it.
# Exits 0 if the file reads back, 1 if it doesn't, 2 if that couldn't be tested.

[ $# = 1 ] && [ -b "$1" ] || { echo "usage: $0 <scratch block device>" >&2; exit 2; }
dev=$1
mnt=$(mktemp -d) || exit 2

fail() { echo "$*" >&2; umount "$mnt" 2>/dev/null; rmdir "$mnt"; exit 2; }

# -f isn't given: format refuses a device with a filesystem on it
bcachefs format -q --encrypted --no_passphrase "$dev" </dev/null || fail "format failed"
mount -t bcachefs "$dev" "$mnt"					|| fail "mount failed"

touch "$mnt/f"
bcachefs set-file-option --nocow=1 "$mnt/f"			|| fail "setting nocow failed"
head -c 4096 /dev/urandom > "$mnt/f"
sync
before=$(md5sum < "$mnt/f")

bcachefs set-file-option --nocow=0 "$mnt/f"			|| fail "clearing nocow failed"
timeout 60 bcachefs reconcile wait "$mnt" >/dev/null		|| fail "reconcile didn't finish"

echo 1 > /proc/sys/vm/drop_caches
after=$(md5sum < "$mnt/f")

umount "$mnt"; rmdir "$mnt"

if [ "$before" = "$after" ]; then
	echo "OK: the file reads back"
else
	echo "BUG: the file can't be read back once nocow is off"
	exit 1
fi
