# My Caelestia tweaks

Small vibe-codded modules for [caelestia shell](https://github.com/caelestia-dots/shell)


<div align="center">
<table style="border-collapse: collapse; border: none;">
<tr>
<td align="center" width="50%" style="padding: 15px; border: none;">
<b>aichat</b><br><br>
<img src="./docs/aichat.gif" width="100%" style="border-radius: 12px; box-shadow: 0 4px 15px rgba(0,0,0,0.3);"/>
</td>
<td align="center" width="50%" style="padding: 15px; border: none;">
<b>battery animation</b><br><br>
<img src="./docs/battery.gif" width="100%" style="border-radius: 12px; box-shadow: 0 4px 15px rgba(0,0,0,0.3);"/>
</td>
</tr>
<tr>
<td align="center" width="50%" style="padding: 15px; border: none;">
<b>Hourly weather</b><br><br>
<img src="./docs/hourlyweather.gif" width="100%" style="border-radius: 12px; box-shadow: 0 4px 15px rgba(0,0,0,0.3);"/>
</td>
<td align="center" width="50%" style="padding: 15px; border: none;">
<b>Notes</b><br><br>
<img src="./docs/notes.gif" width="100%" style="border-radius: 12px; box-shadow: 0 4px 15px rgba(0,0,0,0.3);"/>
</td>
</tr>
<tr>
<td align="center" width="50%" style="padding: 15px; border: none;">
<b>Screen time</b><br><br>
<img src="./docs/screentime.gif" width="100%" style="border-radius: 12px; box-shadow: 0 4px 15px rgba(0,0,0,0.3);"/>
</td>
<td align="center" width="50%" style="padding: 15px; border: none;">
<b>Updates</b><br><br>
<img src="./docs/updates.gif" width="100%" style="border-radius: 12px; box-shadow: 0 4px 15px rgba(0,0,0,0.3);"/>
</td>
</tr>
</table>
</div>

## Install

You need `git` and caelestia installed from the package. Tested with caelestia-shell 2.7.0 and caelestia-cli 2.0.0.

```sh
git clone https://github.com/MathieuMarthy/my-caelestia-tweaks
cd my-caelestia-tweaks
./tweaks install              # or ./tweaks install my-module
```

The shell restarts by itself. If you run the command outside your graphical session (TTY, SSH), log out and back in afterwards.

Then install the pacman hook, which reapplies the modules after each caelestia update:

```sh
sudo mkdir -p /etc/pacman.d/hooks
./tweaks hook | sudo tee /etc/pacman.d/hooks/caelestia-tweaks.hook
```

The hook contains the path to the repo: reinstall it if you move the folder. Without the hook, run `./tweaks rebuild` after each caelestia update.

## Commands

| Command | Effect |
|---|---|
| `./tweaks install [module...]` | enable modules (all by default), then restart the shell |
| `./tweaks remove [module...]` | disable modules (all by default), then restart the shell |
| `./tweaks update` | `git pull`, rebuild, then restart the shell |
| `./tweaks rebuild` | rebuild only; run `caelestia shell restart -d` to see the result |
| `./tweaks status` | list modules: active, inactive or broken |
| `./tweaks hook` | print the pacman hook |

Run these commands without `sudo`. `install`, `remove`, `update` and `rebuild` return 1 if an enabled module was skipped, even when the others were applied.

If the shell does not start, the command says so. `./tweaks remove` brings back the stock version.

To uninstall everything: `./tweaks remove`, then `sudo rm /etc/pacman.d/hooks/caelestia-tweaks.hook` and `rm -r ~/.config/caelestia-tweaks`.


## Modules details
### aichat

Adds an AI chat tab to the dashboard, for now with Google's Gemini, with images, a choice of model and of thinking level.

It needs an API key from [Google AI Studio](https://aistudio.google.com/apikey). Save it alone, unencrypted, in `~/.config/caelestia/gemini-api-key`, readable only by you (`chmod 600`). The tab sees it the next time the dashboard opens. With a free key, Google may use what you send to improve its products. A Google AI Pro or Ultra subscription doesn't pay for API calls directly, but its monthly Google Cloud credits can.

Enter sends and Shift+Enter starts a new line. Ctrl+V pastes an image from the clipboard, and the clip button picks an image file. Each block of code in a reply has a button that copies it alone. The last model and thinking level chosen are saved in `~/.local/state/caelestia/aichat.json`. The chat is sent to Google, and only kept in memory: it is lost when the shell restarts, or with the button that starts a new chat. The whole chat is sent with each message, images included, so a chat holds about 13 MB of images. The model list comes from the API each time the shell starts, without the models for images, speech or embeddings, those that can't think, and Gemini 2 and older, which don't take a thinking level. A few models don't accept every level: Gemini then says so, and the message comes back in the input.

### battery

Shows the battery level as a filled card in the bar popout. This card and the one in the Performance tab turn green while plugged in, with a moving shine while charging.

### hourlyweather

Adds a button to the Weather tab that switches between the 7 days and the next 24 hours, with a temperature curve. The hourly forecast, also on the lock screen, starts at the right hour when the location is in another time zone.

### notes

Adds a Notes tab to the dashboard, with several notes that can be pinned.

Type `- ` at the start of a line for a bullet, or `[] ` for a checkbox. Enter continues the list, and ends it on an empty item. Click a box to tick it. The button next to the title also adds or removes a checkbox.

The tab saves within a second of each change, unencrypted, in `~/.local/share/caelestia/notes.json`. Removing the module keeps this file. Stop the shell before editing it by hand, or your changes will be overwritten.

### screentime

Adds a Screen time page to caelestia's settings: the time spent each day of the week, and the apps used on the selected day.

Only the active window counts, not the apps in the background, and nothing counts while the session is locked, the computer is asleep or the screen is off, to within a minute for the screen. The time keeps running when you leave the computer unlocked, so watching a video counts. A program in a terminal counts as the terminal, and a website as the browser. A Steam game takes the name and icon of the shortcut that Steam creates for it, if you kept it. The average leaves out today and the days without the computer.

The history starts when the module is installed, and is kept without limit, at about 100 KB a year. Only the names of the apps and their durations are saved, unencrypted, in one file per month in `~/.local/share/caelestia/screentime`. Removing the module keeps them. They are saved every 5 minutes, and when the screen locks or the computer goes to sleep, so up to 5 minutes can be lost when the shell stops. Stop the shell before editing them by hand, or your changes will be overwritten.

### updates

Adds an icon to the status icons of the bar when there are updates: packages, AUR, caelestia dots, Flatpak and firmware. A badge on it shows the number of updates, without those of firmware. Hover it for the number of updates of each source and a button that installs them all. The details list each update, with a button that installs only those of the selected source. Firmware, such as the BIOS, has its own button there, and a dot on the icon.

The commands run in a terminal hidden in the `updates` special workspace of Hyprland, with the progress in the panel. The shell asks for the password of `sudo` in a window, once per update. When a command asks a question, such as whether to review an AUR package or to remove the packages that the dots no longer use, or when one fails, the icon turns red and a notification offers to show the terminal. A question is recognised by the end of its line, so if nothing moves for long, show the terminal from the panel. Only the confirmation to install, which you gave by clicking, is answered for you, unless a Flatpak application wants new permissions. At the end, a notification lists the configuration files to review (`.pacnew`). A terminal that opens all its windows in one process, such as `kitty --single-instance`, may not stay hidden.

It checks half a minute after the shell starts, then every two hours, and after each update started from the panel. Until the first check, it shows the result of the last one, kept in `~/.local/state/caelestia/updates.json`. `caelestia shell ipc updates check` does it too. When a check fails, for example offline, the last known updates stay and the panel says so. The icon stays hidden if there were none.

By default, it uses `checkupdates` (from `pacman-contrib`), `paru`, `git`, `flatpak` and `fwupdmgr`, and leaves out the sources whose tool is not installed. To find new firmware, fwupd also needs its list to be refreshed: `sudo systemctl enable --now fwupd-refresh.timer`.

To change the sources, copy `modules/updates/files/assets/updates/sources.json` to `~/.config/caelestia/updates.json` and edit it. The next check reads it. Remove the sources you don't use: in your own file, a missing tool is an error. `update-caelestia`, which "Update all" uses, is a script of the module. It runs `paru -Syu`, or `yay` or `pacman` without `paru`, then `caelestia update` without its full-screen review. It only works if you installed the dots with `caelestia install`: otherwise, set `updateAll` to `paru -Syu` for Pacman and AUR. If you refuse to remove the packages that the dots no longer use, the dots are not updated: run `caelestia update` in a terminal to choose which ones to keep.

| Key | Effect |
|---|---|
| `interval` | minutes between two checks, at least 5 |
| `name`, `icon` | shown in the panel, with the name of a [Material Symbol](https://fonts.google.com/icons) |
| `check` | shell command that prints one update per line: `name old -> new`, or a name and a version separated by a tab, or any text. The JSON of `fwupdmgr` works too. It has failed if it exits with an error code and prints an error |
| `update` | shell command that installs the updates of this source |
| `updateAll` | command that "Update all" runs instead of `update`. It runs the commands in the order of the file, and only once when several sources have the same one |
| `separate` | `true` to leave it out of "Update all" and give it its own button |
| `needsCharger` | `true` to turn that button off on battery |
| `note` | text shown next to the button of the source |

## How it works

The package files are never modified. The script copies the stock version to `~/.config/quickshell/caelestia`, which Quickshell loads first, and applies the enabled modules to it. This copy is regenerated every time, so don't keep any changes in it.

A module that no longer applies is skipped entirely and does not affect the others. The terminal shows the reason, and `rebuild` and the pacman hook also send a notification. A patch can also apply cleanly and still break the UI, so check your modules after a big update.

The list of enabled modules is in `~/.config/caelestia-tweaks/enabled`, managed by `install` and `remove`.

The pacman hook does not restart the shell: changes show up the next time it starts. If the hook fails, the error is in pacman's output; run `./tweaks rebuild` in that case.

## Creating a module

```
modules/my-module/
    files/          # new files, at the same paths as in caelestia
    change.patch    # changes to existing files
```

At least one of the two is required. Put as much as possible in `files/` and keep the patch minimal, so it survives updates better. `files/` cannot replace an existing file. Modules are applied in alphabetical order.

To create `change.patch`, start from a copy of the stock version:

```sh
mkdir -p ~/path/to/repo/modules/my-module
rm -rf /tmp/caelestia-edit    # always start clean, or the patch may depend on another module
cp -r /etc/xdg/quickshell/caelestia /tmp/caelestia-edit
cd /tmp/caelestia-edit
git init -q && git add -A
# edit the existing files, then:
git diff > ~/path/to/repo/modules/my-module/change.patch
```

Each module gets its own branch, merged into `main` once the module has been tested alone and with the others. On a local branch, use `install` or `rebuild`: `update` fails until the branch tracks one on GitHub (`git push -u`).

## Checks

```sh
./dev                                  # all the checks
./dev bats tests                       # any command, here only the tests of the script
./dev qmlformat -i modules/my-module/files/services/MyService.qml
./dev bash                             # a terminal in the container
```

`./dev` only needs Docker, usable without `sudo`, and a network connection to look for a new caelestia release. It runs the command in a container that has the latest caelestia release and the right version of each tool, without touching your config or your running shell. The first run takes several minutes, and so does the first one after a caelestia release. To update the tools too, run `docker pull archlinux` first.

The checks are in `check.sh`:

- `shellcheck` and `shfmt` on the scripts;
- the tests of `tweaks`, in `tests/`;
- for each module alone, then for all of them: the module applies, its tests pass, and the QML files it adds or changes have no `qmlformat` difference and no `qmllint` warning.

The tests of a module are in `tests/my-module.qml`. `check.sh` copies this file into the patched caelestia and runs it with Quickshell on a virtual screen, so it can import caelestia's components and simulate the mouse. It must print `PASS` for each test that passes and exit with `Qt.exit(0)`, or another code if a test fails. An error logged by a file of a module is a failure too. `tests/hourlyweather.qml` is an example.

The tests don't cover the look, Hyprland or a change in the format of the data they replace, so they don't replace a look at the result on screen.

GitHub runs the same checks on each pull request and on `main`, and every week to find out when a new version of caelestia breaks a module. In a public repo, GitHub stops the weekly run after 60 days without activity: turn it back on in the Actions tab.

## License

GPL-3.0
