#!/bin/sh
# Runs update commands one after the other in a terminal, then has the shell check again.
# Usage: run_updates.sh shell-pid command...

pid=$1
shift
failed=
stopped=
trap 'stopped=1' INT # Ctrl-C cancels the next commands too, but not the check

for command; do
    [ -z "$stopped" ] || break
    printf '\033[1m==> %s\033[0m\n' "$command"
    sh -c "$command" || failed="$failed
  $command"
    echo
done

qs ipc --pid "$pid" call updates check > /dev/null 2>&1

if [ -z "$failed" ]; then
    printf '\033[1;32mUpdate finished.\033[0m\n'
else
    printf '\033[1;31mThese commands failed:\033[0m%s\n' "$failed"
fi
printf 'Press Enter to close this window...'
read -r _
