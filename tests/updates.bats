#!/usr/bin/env bats
# Tests of modules/updates/files/assets/updates, which runs the update commands. The rest is in updates.qml.

bats_require_minimum_version 1.5.0

setup() {
    ASSETS=$BATS_TEST_DIRNAME/../modules/updates/files/assets/updates
    DIR=$BATS_TEST_TMPDIR/state
}

# Runs commands in the background, in a real terminal. Keys are typed by writing to $DIR.keys.
start() {
    mkfifo "$DIR.keys"
    printf '%s\n' "$ASSETS/run.py" "$DIR" "$@" > "$DIR.args"
    python3 -c '
import os, pty, sys
args = open(sys.argv[1] + ".args").read().splitlines()
keys = os.open(sys.argv[1] + ".keys", os.O_RDWR)
os.dup2(keys, 0)
pty.spawn(args)' "$DIR" > "$DIR.out" 2>&1 3>&- &
    RUNNER=$!
}

teardown() {
    [[ -z ${RUNNER:-} ]] || kill "$RUNNER" 2> /dev/null || true
}

state() { # expression on the state s
    python3 -c 'import json, sys; s = json.load(open(sys.argv[1] + "/state.json")); print(eval(sys.argv[2]))' "$DIR" "$1"
}

wait_for() { # expression
    for _ in {1..60}; do
        [[ $(state "$1" 2> /dev/null) != True ]] || return 0
        sleep 0.1
    done
    cat "$DIR/state.json" "$DIR.out"
    return 1
}

@test "runs the commands in order, then closes by itself" {
    start "echo one" "echo two"
    wait_for 's["status"] == "done"'
    wait "$RUNNER"
    [[ $(grep -oE '^(one|two)' "$DIR.out" | tr '\n' ' ') == "one two " ]]
    [[ $(stat -c %a "$DIR") == 700 ]]
}

@test "continues after a failure, and stays open" {
    start "exit 3" "echo two"
    wait_for 's["status"] == "failed"'
    [[ $(state 's["failed"]') == "['exit 3']" ]]
    grep -q two "$DIR.out"
    kill -0 "$RUNNER"
    echo > "$DIR.keys"
    wait_for 's["status"] == "closed"'
}

@test "says yes to the question that the user already answered" {
    start "printf ':: Proceed with installation? [Y/n] '; read -r a; echo answer=\$a"
    wait_for 's["status"] == "done"'
    grep -q "answer=" "$DIR.out"
}

@test "waits for the user at any other question" {
    for question in ':: Proceed to review? [Y/n]: ' 'Remove b? [y/N] ' '==> ' 'Perform operation? [Y|n]: ' 'password for me: ' ':: ' 'Ok to proceed? (y) ' 'Continue (y/N) ' 'Press Enter to continue...'; do
        rm -rf "$DIR" "$DIR.keys"
        start "printf '$question'; read -r a; echo answer=\$a"
        wait_for 's["status"] == "running" and s.get("waiting")'
        echo n > "$DIR.keys"
        wait_for 's["status"] == "done" and not s["waiting"]'
        grep -q "answer=n" "$DIR.out"
    done
}

@test "waits for the user in a pager" {
    start "printf '\033[?1049hfile'; read -r a; printf '\033[?1049l'"
    wait_for 's.get("waiting")'
    echo > "$DIR.keys"
    wait_for 's["status"] == "done"'
}

@test "a long silent step is not a question" {
    start "echo 'Compiling:'; printf 'building [12%%]'; sleep 4"
    sleep 3.5
    [[ $(state 's["status"], s["waiting"]') == "('running', False)" ]]
}

@test "shows the progress of pacman and flatpak" {
    start "printf ' Total (3/9)  10 MiB  2 MiB/s 00:10 [###---]  40%%\r'; sleep 1; printf '\n( 12/136) upgrading gdb   [####] 100%%\r'; sleep 1; printf '\nUpdating 1/4… ###  50%%'; sleep 1"
    wait_for 's.get("progress") == 0.4 and s["label"] == "Downloading"'
    wait_for 's.get("progress") == 12 / 136 and s["label"] == "12/136 gdb"'
    wait_for 's.get("progress") == 0.25'
    wait_for 's["status"] == "done"'
}

@test "lists the configuration files to review" {
    start "echo 'warning: /etc/a.conf installed as /etc/a.conf.pacnew'; printf '\033[1m  /home/me/b.lua.new\033[0m\n'; echo 'see https://example.org/news'"
    wait_for 's["status"] == "done"'
    [[ $(state 's["review"]') == "['/etc/a.conf.pacnew', '/home/me/b.lua.new']" ]]
}

@test "Ctrl-C cancels the next commands" {
    start "echo ready; sleep 30" "echo next"
    wait_for '"ready" in s.get("label", "")'
    printf '\003' > "$DIR.keys"
    wait_for 's["status"] == "failed"'
    run ! grep -q "^next" "$DIR.out"
}

@test "closing the window stops the commands" {
    start "echo ready; sleep 33.7"
    wait_for '"ready" in s.get("label", "")'
    kill -HUP "$(state 's["pid"]')"
    wait_for 's["status"] == "closed"'
    sleep 0.3
    run ! pgrep -f "sleep 33.7"
}

@test "asks the shell for the password of sudo" {
    # As sudo does, with a wrong password first.
    start "\$SUDO_ASKPASS > '$DIR.first'; \$SUDO_ASKPASS > '$DIR.second'; true" "command -v sudo"
    wait_for 's.get("ask", "").endswith("first")'
    [[ $(state 's["waiting"]') == False ]]
    [[ $(stat -c '%a %F' "$DIR/password") == "600 fifo" ]]
    echo "it's wrong" > "$DIR/password"
    wait_for 's.get("ask", "").endswith("retry")'
    echo secret > "$DIR/password"
    wait_for 's["status"] == "done"'
    [[ $(cat "$DIR.first" "$DIR.second") == $'it\'s wrong\nsecret' ]]
    grep -q "updates/bin/sudo" "$DIR.out"
    run ! grep -rq "secret\|wrong" "$DIR"
    [[ ! -e $DIR/password && ! -e $DIR/ask ]]
}

@test "cancelling the password is a failure" {
    start "\$SUDO_ASKPASS"
    wait_for 's.get("ask", "") != ""'
    echo > "$DIR/password"
    wait_for 's["status"] == "failed"'
}

@test "a program left in the background doesn't keep it running" {
    start "setsid sleep 20 & echo started"
    wait_for 's["status"] == "done"'
}

@test "a failed run that is closed late doesn't hide the next one" {
    start "false"
    wait_for 's["status"] == "failed"'
    echo '{"pid": 1, "status": "running"}' > "$DIR/state.json"
    echo > "$DIR.keys"
    wait "$RUNNER" || true
    [[ $(state 's["status"]') == running ]]
}

@test "sees what a command asks as soon as it starts" {
    start "echo one" "printf ':: Proceed with installation? [Y/n] '; read -r a" "printf 'Remove b? [y/N] '; read -r a"
    wait_for 's.get("waiting") and s["label"] == "Remove b? [y/N]"'
    echo > "$DIR.keys"
    wait_for 's["status"] == "done"'
}

@test "doesn't accept the new permissions of a Flatpak application" {
    start "echo 'New org.a.b permissions:'; echo '    ipc  network'; printf 'Proceed with these changes to the user installation? [Y/n]: '; read -r a"
    wait_for 's.get("waiting")'
    echo n > "$DIR.keys"
    wait_for 's["status"] == "done"'
}

@test "a command that hides Ctrl-C doesn't make the update a success" {
    start "trap 'exit 0' INT; echo ready; sleep 30 & wait"
    wait_for '"ready" in s.get("label", "")'
    printf '\003' > "$DIR.keys"
    wait_for 's["status"] == "failed" and len(s["failed"]) == 1'
}

@test "asks for one password at a time" {
    start "\$SUDO_ASKPASS > '$DIR.1' & \$SUDO_ASKPASS > '$DIR.2'; wait"
    for password in one two; do
        wait_for 's.get("ask", "") != ""'
        until [[ -p $DIR/password ]]; do sleep 0.1; done
        echo $password > "$DIR/password"
        wait_for "'$password' in open('$DIR.1').read() + open('$DIR.2').read()"
    done
    wait_for 's["status"] == "done"'
}

@test "a shell restarted by an update doesn't keep its environment" {
    mkdir "$DIR.bin"
    printf '#!/bin/sh\necho "$@" > "%s"\nenv >> "%s"\n' "$DIR.env" "$DIR.env" > "$DIR.bin/qs"
    chmod +x "$DIR.bin/qs"
    LC_ALL='' PATH=$DIR.bin:$PATH start "PATH=/opt/x:\$PATH qs -c caelestia"
    wait_for 's["status"] == "done"'
    [[ $(head -1 "$DIR.env") == "-c caelestia" ]]
    grep -q "^PATH=/opt/x:$DIR.bin:" "$DIR.env"
    run ! grep -E 'ASKPASS|^UPDATES|^LC_ALL' "$DIR.env"
}

@test "Ctrl-C also closes a failed run" {
    start "false"
    wait_for 's["status"] == "failed"'
    sleep 0.3
    printf '\003' > "$DIR.keys"
    wait_for 's["status"] == "closed"'
}

# Fake paru, or another tool, and caelestia, which write what they do to $DIR.log.
fake_tools() { # exit code, tool
    local tool=${2:-paru}
    mkdir "$DIR.bin"
    printf '#!/bin/sh\necho "%s $*" >> "%s"\nexit %s\n' "$tool" "$DIR.log" "$1" > "$DIR.bin/$tool"
    # As the real one, it opens its review in a terminal, and pacman asks its questions on stderr.
    # shellcheck disable=SC2016 # expanded by the fake caelestia
    printf '#!/bin/sh\necho "caelestia $*" >> "%s"\n[ ! -t 1 ] || { echo review >> "%s"; exit; }
[ -t 0 ] && [ ! -t 2 ] || exit 1\necho list\nprintf ":: Do you want to remove these packages? [Y/n] " >&2\nread -r a; [ "$a" = y ]\n' \
        "$DIR.log" "$DIR.log" > "$DIR.bin/caelestia"
    chmod +x "$DIR.bin"/*
    PATH=$DIR.bin:$PATH
}

@test "updates the dots without the review of caelestia, but asks before removing packages" {
    fake_tools 0
    start "update-caelestia"
    wait_for 's.get("waiting") and "remove these packages" in s["label"]'
    echo y > "$DIR.keys"
    wait_for 's["status"] == "done"'
    [[ $(cat "$DIR.log") == $'paru -Syu\ncaelestia update --no-upgrade' ]]
}

@test "refusing to remove the packages is a failure" {
    fake_tools 0
    start "update-caelestia"
    wait_for 's.get("waiting")'
    echo n > "$DIR.keys"
    wait_for 's["status"] == "failed"'
}

@test "doesn't update the dots when the packages fail" {
    fake_tools 1
    start "update-caelestia"
    wait_for 's["status"] == "failed"'
    [[ $(cat "$DIR.log") == "paru -Syu" ]]
}

@test "updates the packages with yay without paru" {
    fake_tools 1 yay
    start "update-caelestia"
    wait_for 's["status"] == "failed"'
    [[ $(cat "$DIR.log") == "yay -Syu" ]]
}

@test "sudo remembers the password until the end, once it was given" {
    mkdir "$DIR.bin"
    printf '#!/bin/sh\necho "sudo $*" >> "%s"\n' "$DIR.sudo" > "$DIR.bin/sudo"
    printf '#!/usr/bin/env python3\nimport sys\nsys.path.insert(0, "%s")\nsys.dont_write_bytecode = True\nimport run\nrun.SUDO_REFRESH = 0.1\nrun.Runner(sys.argv[1], sys.argv[2:]).run()\n' \
        "$ASSETS" > "$DIR.bin/run.py"
    chmod +x "$DIR.bin"/*
    ASSETS=$DIR.bin PATH=$DIR.bin:$PATH start "sleep 1; cp '$DIR.sudo' '$DIR.before'; \$SUDO_ASKPASS; sleep 1"
    wait_for 's.get("ask", "") != ""'
    [[ ! -e $DIR.before ]]
    echo secret > "$DIR/password"
    wait_for 's["status"] == "done"'
    [[ $(sort -u "$DIR.sudo") == "sudo -n -v" ]]
}
