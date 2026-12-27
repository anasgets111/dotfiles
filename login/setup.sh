#!/usr/bin/env bash
# Installs the login screen as root-owned copies: whoever can edit it can run commands as anyone who logs in.
#   setup.sh install MANTLE   copy everything; starts and switches nothing. Run again after an edit
#   setup.sh on               use it from the next boot instead of Ly
#   setup.sh off              back to Ly from the next boot
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
[ "$(id -u)" = 0 ] || { echo "run it as root" >&2; exit 1; }
owner=${SUDO_USER:?run it through sudo, as the person whose theme it follows}
engine=/usr/local/lib/mantle-greeter
etc=/etc/greetd

install_files() {
    local built
    built=$(dirname "$(readlink -f "${1:?the path of the mantle binary to install}")")
    grep -q 'not starting as a greeter' "$built/mantle" || { echo "$built/mantle has no login screen support" >&2; exit 1; }
    pacman -S --needed --noconfirm greetd
    install -Dm755 -t "$engine" "$built/mantle" "$built/mantle-renderer"
    install -d -m755 /var/lib/greeter
    install -d -o greeter -g greeter /var/lib/greeter/state
    [ "$(getent passwd greeter | cut -d: -f6)" = /var/lib/greeter ] || usermod -d /var/lib/greeter greeter
    # What this machine starts in everyone's session, such as a dictation service, only fails in this one.
    local masks=/var/lib/greeter/.config/systemd/user unit
    rm -rf "$masks"
    install -d -m755 "$masks"
    for unit in xdg-desktop-portal.service /etc/systemd/user/*.target.wants/*.service; do
        [ "${unit##*/}" = "*.service" ] || ln -s /dev/null "$masks/${unit##*/}"
    done
    install -d -m755 -o "$owner" -g "$(id -gn "$owner")" /var/lib/mantle-login

    # Checked beside the old one, then swapped, so a broken edit never replaces a working screen.
    local new=$etc/mantle.new
    rm -rf "$new"
    mkdir "$new"
    cp -rL "$here"/{shell.lua,synced.lua,wallpaper.svg,config,components,lib,shaders} "$new"
    echo 'return require("synced").colours' > "$new/config/wallpaper_colours.lua"
    chown -R root:root "$new"
    chmod -R u=rwX,go=rX "$new"
    runuser -u greeter -- env -i HOME=/var/lib/greeter PATH=/usr/bin GREETD_SOCK=none "$engine/mantle" check -c "$new"
    rm -rf "$etc/mantle"
    mv "$new" "$etc/mantle"
    install -m644 -t "$etc" "$here"/system/{niri.kdl,hyprland.lua,config.toml}
    install -m755 "$here/system/start" "$etc/start"
    install -m644 "$here/system/pam" /etc/pam.d/greetd
    echo "installed. Try it with: sudo systemctl start greetd (Ctrl+Alt+F2 comes back)"
}

case ${1:-} in
    install) install_files "${2:-}" ;;
    on) systemctl disable ly@tty2 && systemctl enable greetd ;;
    off) systemctl disable greetd && systemctl enable ly@tty2 ;;
    *) sed -n '2,5s/^# \?//p' "$0"; exit 2 ;;
esac
