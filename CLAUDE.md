# Working on this repo

Personal UI modules for the caelestia shell (QML, run by Quickshell), managed by the `tweaks` script. Read `README.md` first: it explains the commands, how the copy is built and the module format.

## Rules

- **One branch per feature.** Never develop on `main`, which must always be installable. Several commits per branch are fine.
- **Everything is tested before it is merged**, alone and with the other modules.
- **Every module has automated tests** in `tests/<module>.qml`, written with the module and not after it. They run in the real caelestia, not on fake components. Cover each behaviour the user sees, how it interacts with the rest of the shell, and each bug fixed.
- **Everything is reviewed by a code review subagent before it is merged**: a full review for the modules and `tweaks`, a light one for the rest (see "Code review").
- **Commits and PR titles follow [Conventional Commits](https://www.conventionalcommits.org/):** `type(scope): description`, in the imperative and starting in lowercase. The scope is the module name, as in `feat(notes): add pins`. Leave it out for the rest of the repo, as in `docs: explain the pacman hook`.
- **Keep the demo GIFs up to date.** Each module has a demo in `docs/<module>.gif`, shown in the README. Every new module, and every change to what a module shows, records its demo again in the same branch.
- **Merge into `main` or push only when the user asks for it.**
- Never edit `/etc/xdg/quickshell/caelestia` (owned by the package) or `~/.config/quickshell/caelestia` (generated, overwritten on each rebuild).
- Modules stay independent: a module must never need another one, and each must install and uninstall on its own.
- The repo is public and in English: code, comments, messages, docs and commits. No personal data, secrets or machine-specific paths.

## Choosing an approach

Use the first option that is enough:

1. An existing setting in `~/.config/caelestia/shell.json`: no module needed, tell the user.
2. New QML files in `files/`, plugged in by a one- or two-line patch. Preferred, because it survives updates best.
3. A larger patch, only to change existing behaviour.

Reuse caelestia's own components, services and config instead of rewriting them. QML import paths cannot contain hyphens, so name folders inside `files/` in lowercase without separators.

## Workflow

1. **Branch:** `git switch -c my-module main`.
2. **Build the module** in `modules/my-module/`, following "Creating a module" in the README, and its tests in `tests/my-module.qml`, following `tests/hourlyweather.qml`. Use fixed data and no network. Check that the test of a bug fails without the fix.
3. **Run `./dev`**, which runs all the checks in a container, including the tests of the modules, with each module alone and then all of them. It leaves the user's config and running shell alone. The CI runs the same checks. Don't use the tools installed on the machine: their versions differ, and `qmlformat` may be the Qt 5 one. If `tweaks` changed, add a test in `tests/tweaks.bats` for each bug fixed. To see what a module changes:

   ```sh
   sandbox=$(mktemp -d)
   env -u WAYLAND_DISPLAY XDG_CONFIG_HOME="$sandbox" ./tweaks install my-module
   diff -r /etc/xdg/quickshell/caelestia "$sandbox/quickshell/caelestia"
   ```

   The diff must show only the intended changes and the `.caelestia-tweaks` marker.
4. **Commit** on the branch, so the review covers a fixed state.
5. **Review** with a subagent (see below), fix, test again and commit the fixes.
6. **Record the demo** in `docs/<module>.gif` if the module is new or looks different. Film the real module in the container of `./dev`, with fake data, never the user's screen: a copy of `tests/<module>.qml` with a fake cursor, recorded with `xvfb-run` and `ffmpeg -f x11grab`, then turned into a GIF of 15 fps. Keep the style of the other GIFs: same plum background, at most 932 pixels wide, 10 to 20 seconds. Add it to the README table if it is new, and commit it.
7. **Test for real:** `./tweaks install my-module` restarts the user's shell, so ask first. `install` adds to the modules already enabled: to test alone, note `./tweaks status`, run `./tweaks remove`, install only the new module, then install the others again. Check `caelestia shell log` for QML errors and let the user confirm the result on screen. Check that `./tweaks remove my-module` works too. Modules come from the checked-out branch, so remove an unmerged module before switching back to `main`.
8. **Merge** into `main` when the user agrees, then delete the branch. Update the tested caelestia version in the README if it changed.

## Code review

Start a new subagent that has not seen the conversation. Give it the branch, the goal of the change and the instructions of one of these reviews. Keep the request to what the change can break: the cost depends on what the reviewer has to check, not on the size of the diff.

**Light review**, when only tests, CI, `check.sh`, `dev`, the Dockerfile or docs changed:

- Read `git diff main...HEAD`, and other files only when the diff can't be understood without them. Run nothing and change nothing.
- Report only serious problems: a check that can pass when it should fail, a broken CI, or docs that are wrong. Give the file, the line and a minimal fix.

**Full review**, when a module or `tweaks` changed. If the branch also changes other files, they get the light review's instructions:

- Review `git diff main...HEAD` and the code it touches. Look for real bugs, broken independence between modules, patches larger than needed, fragility across caelestia updates, and docs that don't match the behaviour.
- Reproduce each problem when possible. Report findings from most to least serious, with file and line, a concrete scenario and a minimal fix. Separate bugs from style, and don't invent problems.
- Read-only: don't change the repo, the user's config or the running shell. Test on a copy in a temporary folder, with `XDG_CONFIG_HOME` redirected and `WAYLAND_DISPLAY` unset.

Then check the findings yourself before acting on them, fix the confirmed ones, and tell the user what was found, fixed and left out. If the fixes are substantial, run another review, only on the fixes.
