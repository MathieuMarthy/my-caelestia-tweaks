#!/usr/bin/env bash
# Runs all the checks. It needs the tools of the Dockerfile, so use ./dev to run it.
set -euo pipefail
shopt -s globstar nullglob

SRC=/etc/xdg/quickshell/caelestia
cd "$(dirname "$(readlink -f "$0")")"
failed=()

check() { # title, command
    echo "== $1"
    "${@:2}" || failed+=("$1")
}

# Installs modules in a temporary folder, runs their tests, then checks the QML files they add or change.
# The other files are not checked: caelestia has warnings of its own.
# set -e is off here (called before ||), so each step handles its own failure.
check_modules() (
    sandbox=$(mktemp -d)
    trap 'rm -rf "$sandbox"' EXIT
    XDG_CONFIG_HOME=$sandbox/config ./tweaks install "$@" || return 1
    # As in a real home: Quickshell only watches the folders of apps that exist when it starts.
    mkdir -p "$sandbox/home/.local/share/applications" || return 1
    # Since caelestia 2.7, ColouredIcon loads a theme icon from two threads at once, which crashes
    # Quickshell most of the time here. With its own logo, caelestia draws a shape instead of the OS icon.
    mkdir -p "$sandbox/config/caelestia" &&
        echo '{"general": {"logo": "caelestia"}}' > "$sandbox/config/caelestia/shell.json" || return 1

    code=0
    shell=$sandbox/config/quickshell/caelestia
    for file in "$shell"/**/*.qml; do
        cmp -s "$file" "$SRC/${file#"$shell/"}" || echo "@${file#"$shell/"}["
    done > "$sandbox/changed"
    while read -r module; do
        [[ -e tests/$module.qml ]] || { echo "no tests for $module" && continue; }
        # In caelestia's folder, so the test can import its files, and is linted below with the module's.
        test=$shell/test-$module.qml
        cp "tests/$module.qml" "$test" || return 1
        # Errors in the files of the modules also fail, as "@path/File.qml[line]: TypeError: ...".
        # --foreground lets Ctrl-C stop the test. The time zone is not the container's UTC, which would hide mistakes.
        if TZ=America/New_York HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/config XDG_RUNTIME_DIR=$sandbox QT_QPA_PLATFORM=xcb \
            timeout --foreground 240 dbus-run-session xvfb-run -a qs -p "$test" &> "$sandbox/log" &&
            grep -F PASS "$sandbox/log" && ! grep 'Error: ' "$sandbox/log" | grep -F -f "$sandbox/changed"; then
            continue
        fi
        cat "$sandbox/log"
        code=1
    done < "$sandbox/config/caelestia-tweaks/enabled"

    # qmllint resolves "import qs.services" from a qs/services folder with a qmldir file.
    # Quickshell generates them in memory, so they are missing here.
    mv "$shell" "$sandbox/qs" && cd "$sandbox/qs" || return 1
    files=()
    for file in **/*.qml; do
        dir=$(dirname "$file") name=$(basename "$file" .qml) singleton=
        [[ $dir == . ]] && uri=qs || uri=qs.${dir//\//.}
        grep -q '^pragma Singleton' "$file" && singleton='singleton '
        [[ -e $dir/qmldir ]] || echo "module $uri" > "$dir/qmldir"
        [[ $name != [A-Z]* ]] || echo "$singleton$name 1.0 $name.qml" >> "$dir/qmldir"
        cmp -s "$file" "$SRC/$file" || files+=("$file")
    done
    ((${#files[@]})) || return "$code"

    for file in "${files[@]}"; do
        qmlformat "$file" | diff -u --label "$file" --label "$file (formatted)" "$file" - || code=1
    done
    # Same warnings as caelestia's .qmllint.ini, plus the missing imports and components.
    # The paths are absolute because qmllint wrongly reports singletons with relative ones.
    qmllint -I "$sandbox" --max-warnings 0 \
        --id-shadows-member disable --import warning --unused-imports warning "${files[@]/#/$PWD/}" || code=1
    return "$code"
)

scripts=(tweaks dev check.sh modules/**/*.sh modules/**/bin/*)
check shellcheck shellcheck "${scripts[@]}" tests/*.bats
check shfmt shfmt -i 4 -ci -sr -d "${scripts[@]}" tests/*.bats
check tests bats tests
for module in modules/*/; do
    check "module $(basename "$module")" check_modules "$(basename "$module")"
done
check "all modules" check_modules

if ((${#failed[@]})); then
    printf 'FAILED: %s\n' "${failed[@]}" >&2
    exit 1
fi
echo "All checks passed."
