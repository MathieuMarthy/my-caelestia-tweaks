#!/usr/bin/env bash
# Tests tweaks in a temporary folder, with fake caelestia, qs and notify-send commands.
set -euo pipefail

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export XDG_CONFIG_HOME=$T/config CAELESTIA_SRC=$T/src PATH=$T/bin:$PATH T
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset WAYLAND_DISPLAY TWEAKS_RESTART
D=$XDG_CONFIG_HOME/quickshell/caelestia
E=$XDG_CONFIG_HOME/caelestia-tweaks/enabled
M=$T/repo/modules

fail() { echo "FAILED: $*" >&2; cat "$T/out" >&2; exit 1; }
# A timeout means a lock was never released.
tweaks() { timeout 10 "$T/repo/tweaks" "$@" > "$T/out" 2>&1; }
patch_for() { # module, old line, new line
    mkdir -p "$M/$1"
    printf -- 'diff --git a/shell.qml b/shell.qml\n--- a/shell.qml\n+++ b/shell.qml\n@@ -1 +1 @@\n-%s\n+%s\n' "$2" "$3" > "$M/$1/change.patch"
}

mkdir -p "$T/bin" "$T/src" "$M/file/files/sub folder" "$XDG_CONFIG_HOME"
cat > "$T/bin/caelestia" <<'SH'
#!/bin/sh
[ "$2" != -s ] || { [ ! -e "$T/start-fails" ]; exit; }
[ -z "$TWEAKS_RESTART" ] || echo "leaked variable" >> "$T/shell"
[ -e "$XDG_CONFIG_HOME/quickshell/caelestia" ] && where=copy || where=stock
echo "$2 $where" >> "$T/shell"
[ ! -e "$T/kill-fails" ] || [ "$2" != -k ] || exit 1
[ "$2" != -r ] || sleep 20 & # the shell stays alive and inherits file descriptors
SH
printf '#!/bin/sh\necho "$@" >> "$T/notifs"\n' > "$T/bin/notify-send"
printf '#!/bin/sh\n' > "$T/bin/qs"
chmod +x "$T"/bin/*
cp "$(dirname "$(readlink -f "$0")")/tweaks" "$T/repo/"
git init -q "$XDG_CONFIG_HOME" # covers a ~/.config tracked in git
echo original > "$T/src/shell.qml"
echo stock > "$T/src/other.qml"
echo new > "$M/file/files/sub folder/N.qml"
patch_for good original modified

# Normal case
tweaks install good file || fail "install"
[[ $(cat "$D/shell.qml") == modified && -f "$D/sub folder/N.qml" ]] || fail "modules not applied"
[[ ! -e $T/notifs ]] || fail "needless notification"
[[ ! -e $T/shell ]] || fail "shell restarted outside a graphical session"

# Broken modules: reported, no leftovers, no effect on the others
patch_for bad missing x
mkdir -p "$M/empty" "$M/collision/files" "$M/symlink/files" "$M/a-leaks/files/other.qml"
echo rogue > "$M/collision/files/shell.qml"
ln -s /dev/null "$M/symlink/files/other.qml"
echo x > "$M/a-leaks/files/other.qml/x.qml" # the patch applies, then the copy fails
patch_for a-leaks original leaked
tweaks install && fail "install must report broken modules"
[[ $(cat "$D/shell.qml") == modified && $(cat "$D/other.qml") == stock ]] || fail "leftovers from a broken module"
[[ $(tr '\n' ' ' < "$XDG_CONFIG_HOME/caelestia-tweaks/broken") == "a-leaks bad collision empty symlink " ]] || fail "wrong list of broken modules"
[[ ! -e $T/notifs ]] || fail "notification sent while the shell restarts"
tweaks rebuild && fail "rebuild must report broken modules"
grep -q bad "$T/notifs" || fail "no notification"
tweaks status && grep -q 'broken.*bad' "$T/out" && grep -q '^active.*good' "$T/out" || fail "status"
tweaks remove a-leaks bad collision empty symlink || fail "remove several modules"

# caelestia update that breaks every module: the copy must stay for the running shell
tweaks remove file || fail "remove"
echo v2 > "$T/src/shell.qml"
tweaks rebuild && fail "rebuild must report the broken module"
[[ $(cat "$D/shell.qml") == v2 ]] || fail "copy missing or outdated"
echo original > "$T/src/shell.qml"

# Empty lines in enabled, leftovers from a killed run
printf '\n\n' >> "$E"
mkdir "$XDG_CONFIG_HOME/quickshell/.caelestia-tweaks.old"
tweaks rebuild || fail "empty line in enabled"
[[ $(ls -A "$XDG_CONFIG_HOME/quickshell") == caelestia ]] || fail "temporary leftovers"

# A second run waits for the first one
exec 8> "$XDG_CONFIG_HOME/caelestia-tweaks/lock"
flock 8
timeout 1 "$T/repo/tweaks" rebuild 8>&- > "$T/out" 2>&1 && fail "lock ignored"
exec 8>&-
tweaks rebuild || fail "lock never released"

# A failure leaves the list unchanged
mv "$T/src" "$T/src2"
tweaks install file && fail "missing source accepted"
[[ $(cat "$E") == good ]] || fail "list changed despite the failure"
mv "$T/src2" "$T/src"
tweaks install ../repo && fail "invalid module name accepted"
grep -q 'unknown module' "$T/out" || fail "wrong error for an invalid module name"
tweaks remove file && fail "removed a module that is not enabled"
printf '#!/bin/sh\nexit 1\n' > "$T/bin/mv"; chmod +x "$T/bin/mv"
tweaks install file && fail "failed swap ignored"
rm "$T/bin/mv"
[[ $(cat "$E") == good ]] || fail "list changed despite the failed swap"

# Restart: stop before the swap, start after it, lock released
export WAYLAND_DISPLAY=test
tweaks remove || fail "remove everything"
[[ ! -e $D ]] || fail "the copy must be gone"
tweaks install good || fail "lock held by the restarted shell"
[[ $(cat "$T/shell") == $'-k copy\n-r stock\n-k stock\n-r copy' ]] || fail "restart order"
tweaks rebuild || fail "rebuild"
[[ $(wc -l < "$T/shell") == 4 ]] || fail "rebuild must not restart the shell"
touch "$T/kill-fails"
tweaks remove && fail "failed stop ignored"
[[ -e $D && $(cat "$E") == good ]] || fail "changed while the shell is still running"
rm "$T/kill-fails"
touch "$T/start-fails"
tweaks install good && fail "failed start ignored"
grep -q 'did not start' "$T/out" || fail "no help after a failed start"
rm "$T/start-fails"

# update fetches new changes
git -C "$T/repo" init -q && git -C "$T/repo" add -A && git -C "$T/repo" commit -qm 1
git clone -q "$T/repo" "$T/clone"
patch_for good original new
git -C "$T/repo" commit -qam 2
rm "$T/shell"
timeout 10 "$T/clone/tweaks" update > "$T/out" 2>&1 || fail "update"
[[ $(cat "$D/shell.qml") == new && $(cat "$T/shell") == $'-k copy\n-r copy' ]] || fail "update had no effect"

# Hook
(unset USER; tweaks hook) || fail "hook without USER"
grep -Fq "runuser -u $(id -un) -- /usr/bin/env \"HOME=$HOME\"" "$T/out" || fail "hook content"

# Copy that does not belong to tweaks
tweaks remove || fail "final remove"
mkdir -p "$D"; echo custom > "$D/shell.qml"
tweaks install file && fail "foreign copy accepted"
[[ $(cat "$D/shell.qml") == custom && ! -s $E ]] || fail "foreign copy or list changed"

echo OK
