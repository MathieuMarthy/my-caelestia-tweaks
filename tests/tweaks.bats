# Tests tweaks in a temporary folder, with fake caelestia, qs and notify-send commands.
# shellcheck disable=SC2030,SC2031 # each test runs in its own subshell, on purpose

bats_require_minimum_version 1.5.0

setup() {
    export T=$BATS_TEST_TMPDIR
    export XDG_CONFIG_HOME=$T/config CAELESTIA_SRC=$T/src PATH=$T/bin:$PATH
    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
    unset WAYLAND_DISPLAY TWEAKS_RESTART
    D=$XDG_CONFIG_HOME/quickshell/caelestia
    E=$XDG_CONFIG_HOME/caelestia-tweaks/enabled
    M=$T/repo/modules

    mkdir -p "$T/bin" "$T/src" "$M/file/files/sub folder" "$XDG_CONFIG_HOME"
    cat > "$T/bin/caelestia" << 'SH'
#!/bin/sh
[ "$2" != ipc ] || { [ ! -e "$T/start-fails" ]; exit; }
[ -z "$TWEAKS_RESTART" ] || echo "leaked variable" >> "$T/shell"
[ -e "$XDG_CONFIG_HOME/quickshell/caelestia" ] && where=copy || where=stock
echo "$2 $where" >> "$T/shell"
[ ! -e "$T/kill-fails" ] || [ "$2" != stop ] || exit 1
[ "$2" != restart ] || sleep 20 3>&- & # the shell stays alive and inherits file descriptors, except the one bats waits for
SH
    # shellcheck disable=SC2016 # expanded when the fake command runs
    printf '#!/bin/sh\necho "$@" >> "$T/notifs"\n' > "$T/bin/notify-send"
    printf '#!/bin/sh\n' > "$T/bin/qs"
    chmod +x "$T"/bin/*
    cp "$BATS_TEST_DIRNAME/../tweaks" "$T/repo/"
    git init -q "$XDG_CONFIG_HOME" # covers a ~/.config tracked in git
    echo original > "$T/src/shell.qml"
    echo stock > "$T/src/other.qml"
    echo new > "$M/file/files/sub folder/N.qml"
    patch_for good original modified
}

# Runs tweaks and checks its exit code. The output goes to a file, because the fake shell
# keeps it open. A timeout means a lock was never released.
tweaks() { # expected exit code, arguments
    local expected=$1 code=0
    shift
    timeout 10 "$T/repo/tweaks" "$@" > "$T/out" 2>&1 || code=$?
    cat "$T/out"
    [[ $code == "$expected" ]]
}

patch_for() { # module, old line, new line
    mkdir -p "$M/$1"
    printf -- 'diff --git a/shell.qml b/shell.qml\n--- a/shell.qml\n+++ b/shell.qml\n@@ -1 +1 @@\n-%s\n+%s\n' "$2" "$3" > "$M/$1/change.patch"
}

@test "install applies patches and files" {
    tweaks 0 install good file
    [[ $(cat "$D/shell.qml") == modified ]]
    [[ -f "$D/sub folder/N.qml" ]]
    [[ ! -e $T/notifs ]]
    [[ ! -e $T/shell ]] # no restart outside a graphical session
}

@test "broken modules are reported and do not affect the others" {
    patch_for bad missing x
    mkdir -p "$M/empty" "$M/collision/files" "$M/symlink/files" "$M/a-leaks/files/other.qml"
    echo rogue > "$M/collision/files/shell.qml"
    ln -s /dev/null "$M/symlink/files/other.qml"
    echo x > "$M/a-leaks/files/other.qml/x.qml" # the patch applies, then the copy fails
    patch_for a-leaks original leaked

    tweaks 1 install
    [[ $(cat "$D/shell.qml") == modified && $(cat "$D/other.qml") == stock ]]
    [[ $(tr '\n' ' ' < "$XDG_CONFIG_HOME/caelestia-tweaks/broken") == "a-leaks bad collision empty symlink " ]]
    [[ ! -e $T/notifs ]] # the notification server is stopped during a restart

    tweaks 1 rebuild
    grep -q bad "$T/notifs"

    tweaks 0 status
    grep -q '^broken.*bad' "$T/out"
    grep -q '^active.*good' "$T/out"

    tweaks 0 remove a-leaks bad collision empty symlink
    [[ $(tr '\n' ' ' < "$E") == "file good " ]]
}

@test "the copy stays when a caelestia update breaks every module" {
    tweaks 0 install good
    echo v2 > "$T/src/shell.qml"
    tweaks 1 rebuild
    [[ $(cat "$D/shell.qml") == v2 ]] # the running shell still reads files from it
}

@test "rebuild ignores empty lines and removes leftovers from a killed run" {
    tweaks 0 install good
    printf '\n\n' >> "$E"
    mkdir "$XDG_CONFIG_HOME/quickshell/.caelestia-tweaks.old"
    tweaks 0 rebuild
    [[ $(ls -A "$XDG_CONFIG_HOME/quickshell") == caelestia ]]
}

@test "a second run waits for the first one" {
    tweaks 0 install good
    exec 8> "$XDG_CONFIG_HOME/caelestia-tweaks/lock"
    flock 8
    run -124 timeout 1 "$T/repo/tweaks" rebuild 8>&-
    exec 8>&-
    tweaks 0 rebuild
}

@test "a missing source leaves the list unchanged" {
    tweaks 0 install good
    rm -r "$T/src"
    tweaks 1 install file
    [[ $(cat "$E") == good ]]
}

@test "a failed swap leaves the list unchanged" {
    tweaks 0 install good
    printf '#!/bin/sh\nexit 1\n' > "$T/bin/mv"
    chmod +x "$T/bin/mv"
    tweaks 1 install file
    [[ $(cat "$E") == good ]]
}

@test "unknown and inactive modules are refused" {
    tweaks 0 install good
    tweaks 1 install ../repo
    grep -q 'unknown module' "$T/out"
    tweaks 1 remove file
    [[ $(cat "$E") == good ]]
}

@test "the shell stops before the swap and starts after it" {
    tweaks 0 install good
    export WAYLAND_DISPLAY=test
    tweaks 0 remove
    [[ ! -e $D ]]
    tweaks 0 install good # fails if the restarted shell holds the lock
    [[ $(cat "$T/shell") == $'stop copy\nrestart stock\nstop stock\nrestart copy' ]]
    tweaks 0 rebuild
    [[ $(wc -l < "$T/shell") == 4 ]] # rebuild does not restart the shell
}

@test "nothing changes when the shell cannot be stopped" {
    tweaks 0 install good
    export WAYLAND_DISPLAY=test
    touch "$T/kill-fails"
    tweaks 1 remove
    [[ -e $D && $(cat "$E") == good ]]
}

@test "a shell that does not start is reported" {
    export WAYLAND_DISPLAY=test
    touch "$T/start-fails"
    tweaks 1 install good
    grep -q 'did not start' "$T/out"
}

@test "update fetches new changes and restarts the shell" {
    tweaks 0 install good
    export WAYLAND_DISPLAY=test
    git -C "$T/repo" init -q
    git -C "$T/repo" add -A
    git -C "$T/repo" commit -qm 1
    git clone -q "$T/repo" "$T/clone"
    patch_for good original new
    git -C "$T/repo" commit -qam 2
    timeout 10 "$T/clone/tweaks" update > "$T/out" 2>&1
    [[ $(cat "$D/shell.qml") == new ]]
    [[ $(cat "$T/shell") == $'stop copy\nrestart copy' ]]
}

@test "the hook runs as the user, even without USER" {
    unset USER
    tweaks 0 hook
    grep -Fq "runuser -u $(id -un) -- /usr/bin/env \"HOME=$HOME\"" "$T/out"
}

@test "a copy that was not created by tweaks is left alone" {
    mkdir -p "$D"
    echo custom > "$D/shell.qml"
    tweaks 1 install file
    [[ $(cat "$D/shell.qml") == custom && ! -s $E ]]
}
