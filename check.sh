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

# Installs modules in a temporary folder, then checks the QML files they add or change.
# The other files are not checked: caelestia has warnings of its own.
# set -e is off here (called before ||), so each step handles its own failure.
check_modules() (
    sandbox=$(mktemp -d)
    trap 'rm -rf "$sandbox"' EXIT
    XDG_CONFIG_HOME=$sandbox/config ./tweaks install "$@" || return 1

    # qmllint resolves "import qs.services" from a qs/services folder with a qmldir file.
    # Quickshell generates them when it starts, but here nothing runs.
    mv "$sandbox/config/quickshell/caelestia" "$sandbox/qs" && cd "$sandbox/qs" || return 1
    files=()
    for file in **/*.qml; do
        dir=$(dirname "$file") name=$(basename "$file" .qml) singleton=
        [[ $dir == . ]] && uri=qs || uri=qs.${dir//\//.}
        grep -q '^pragma Singleton' "$file" && singleton='singleton '
        [[ -e $dir/qmldir ]] || echo "module $uri" > "$dir/qmldir"
        [[ $name != [A-Z]* ]] || echo "$singleton$name 1.0 $name.qml" >> "$dir/qmldir"
        cmp -s "$file" "$SRC/$file" || files+=("$file")
    done
    ((${#files[@]})) || return 0

    code=0
    for file in "${files[@]}"; do
        qmlformat "$file" | diff -u --label "$file" --label "$file (formatted)" "$file" - || code=1
    done
    # Same warnings as caelestia's .qmllint.ini, plus the missing imports and components.
    # The paths are absolute because qmllint wrongly reports singletons with relative ones.
    qmllint -I "$sandbox" --max-warnings 0 \
        --id-shadows-member disable --import warning --unused-imports warning "${files[@]/#/$PWD/}" || code=1
    return "$code"
)

scripts=(tweaks dev check.sh)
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
