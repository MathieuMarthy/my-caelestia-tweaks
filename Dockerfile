# Environment for the checks, the same on every machine and in the CI. Use it through ./dev.
FROM archlinux:latest

RUN pacman -Syu --noconfirm --needed base-devel git cmake ninja \
        qt6-declarative qt6-multimedia qt6-shadertools \
        aubio fftw iniparser libpipewire libqalculate lm_sensors \
        bats diffutils shellcheck shfmt mesa xorg-server-xvfb xorg-xauth ffmpeg \
    && pacman -Scc --noconfirm

# These are only in the AUR, and makepkg refuses to run as root.
RUN useradd -m builder && echo 'builder ALL=(ALL) NOPASSWD: /usr/bin/pacman' > /etc/sudoers.d/builder
RUN for package in libcava qt6-m3shapes-git quickshell-git; do \
        su builder -c "git clone --depth 1 https://aur.archlinux.org/$package.git /tmp/$package \
            && cd /tmp/$package && makepkg -si --noconfirm" || exit 1; \
        rm -rf "/tmp/$package"; \
    done && pacman -Scc --noconfirm

# Docker rebuilds from here when a new version of caelestia is released.
# The last copy adds the QML files that qmllint needs, which are not installed.
ADD https://github.com/caelestia-dots/shell/releases/latest/download/caelestia-shell-latest.tar.gz /tmp/
# The library the shell's plugin needs. Built after the ADD, so each new release of the shell gets the latest one.
RUN su builder -c "git clone --depth 1 https://aur.archlinux.org/caelestia-lib.git /tmp/caelestia-lib \
        && cd /tmp/caelestia-lib && makepkg -si --noconfirm" \
    && rm -rf /tmp/caelestia-lib && pacman -Scc --noconfirm
RUN mkdir /tmp/caelestia && tar xf /tmp/caelestia-shell-latest.tar.gz -C /tmp/caelestia --strip-components 1 \
    && cd /tmp/caelestia \
    && cmake -B build -G Ninja -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_SYSCONFDIR=/etc \
        -DVERSION=0 -DGIT_REVISION=0 -DENABLE_MODULES='plugin;shell' \
    && cmake --build build && cmake --install build \
    && cp -r --update=none build/qml/Caelestia /usr/lib/qt6/qml/ \
    && rm -rf /tmp/caelestia

# The Qt 6 tools are not in the default PATH.
ENV PATH=/usr/lib/qt6/bin:$PATH
# tweaks refuses to run as root, and files written in /repo must belong to the user.
ARG UID=1000
RUN userdel builder && useradd -m -u $UID dev
USER dev
WORKDIR /repo
CMD ["./check.sh"]
