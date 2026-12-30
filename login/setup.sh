#!/usr/bin/env bash
# Installs the login screen as root-owned copies: whoever can edit it can run commands as anyone who logs in.
#   setup.sh MANTLE   copy everything and log in through it from the next boot. Run again after an edit, as
#                     the desktop's card does through pkexec
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
[ "$(id -u)" = 0 ] || { echo "run it as root" >&2; exit 1; }
engine=/usr/local/lib/mantle-greeter
etc=/etc/greetd
owner=${SUDO_USER:-$(id -nu "${PKEXEC_UID:?run it through sudo, as the person whose theme it follows}")}
built=$(dirname "$(readlink -f "${1:?the path of the mantle binary to install}")")
grep -q 'not starting as a greeter' "$built/mantle" || { echo "$built/mantle has no login screen support" >&2; exit 1; }
command -v niri Hyprland >/dev/null || { echo "install niri or hyprland first: the login screen runs in one" >&2; exit 1; }
# Asked first: installing takes a lock, which a running update holds.
pacman -Q greetd >/dev/null 2>&1 || pacman -S --noconfirm greetd
install -Dm755 -t "$engine.new" "$built/mantle" "$built/mantle-renderer"
install -d -m755 /var/lib/greeter
install -d -o greeter -g greeter /var/lib/greeter/state
[ "$(getent passwd greeter | cut -d: -f6)" = /var/lib/greeter ] || usermod -d /var/lib/greeter greeter
# What this machine starts in everyone's session, such as a dictation service, only fails in this one.
masks=/var/lib/greeter/.config/systemd/user
rm -rf "$masks"
install -d -m755 "$masks"
for unit in xdg-desktop-portal.service /etc/systemd/user/*.target.wants/*.service; do
    [ "${unit##*/}" = "*.service" ] || ln -sf /dev/null "$masks/${unit##*/}"
done
install -d -m755 -o "$owner" -g "$(id -gn "$owner")" /var/lib/mantle-login

# Checked beside the old one, then swapped, so a broken edit never replaces a working screen.
new=$etc/mantle.new
rm -rf "$new"
mkdir "$new"
cp -RL "$here"/{shell.lua,synced.lua,version.lua,wallpaper.svg,config,components,lib,shaders} "$new"
echo 'return require("synced").colours' > "$new/config/wallpaper_colours.lua"
chmod -R u=rwX,go=rX "$new"
runuser -u greeter -- env -i HOME=/var/lib/greeter PATH=/usr/bin GREETD_SOCK=none "$engine.new/mantle" check -c "$new"
install -d -m755 "$engine"
mv -f "$engine.new"/* "$engine"
rmdir "$engine.new"
rm -rf "$etc/mantle"
mv "$new" "$etc/mantle"
install -m644 -t "$etc" "$here"/system/{niri.kdl,hyprland.lua,config.toml}
install -m755 "$here/system/start" "$etc/start"
install -m644 "$here/system/pam" /etc/pam.d/greetd
# Takes the place of SDDM, GDM and the like.
systemctl enable --force greetd
echo "installed; the next boot logs in through it"
