#!/bin/sh
# One hash for a login screen, so the desktop can tell the installed copy from this one (`modules/global/login_update.lua`).
#   hash.sh ROOT SYSTEM PAM   the folder of `shell.lua`, the one of `config.toml`, and the PAM file
# It follows `require` from `shell.lua`, so only what the screen loads counts. Comments do not, nor do the three files
# below, which change most days for other parts of the shell: the next install takes them along.
cd "$1" || exit
{
    awk '
        BEGIN {
            split("config.theme config.icons lib.util", shared)
            for (at in shared) seen[shared[at]] = 1
            queue[count = 1] = "shell"
            for (at = 1; at <= count; at++) {
                file = queue[at]
                gsub(/\./, "/", file)
                file = file ".lua"
                print "file " file
                while ((getline line < file) > 0) {
                    if (line ~ /^[ \t]*--/) continue
                    print line
                    while (match(line, /require *\(?"[a-z0-9_.]+"/)) {
                        name = substr(line, RSTART, RLENGTH)
                        line = substr(line, RSTART + RLENGTH)
                        gsub(/^[^"]*"|"$/, "", name)
                        if (!(name in seen)) { seen[name] = 1; queue[++count] = name }
                    }
                }
            }
        }'
    cat wallpaper.svg "$2/config.toml" "$2/niri.kdl" "$2/hyprland.lua" "$2/start" "$3"
} | sha256sum | cut -d' ' -f1
