# Outside a desktop session (TTY, SSH login or `ssh host cmd`), `.profile` was never sourced.
if not set -q DOTFILES
    sh -c '. ~/.profile >/dev/null; env -0' | while read -lz entry
        set -l pair (string split -m1 = -- $entry)
        contains -- $pair[1] PWD SHLVL _; or set -gx $pair[1] $pair[2]
    end
end
