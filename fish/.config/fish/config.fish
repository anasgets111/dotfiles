# 1. Environment
fish_add_path -g -a /mnt/Work/0Coding/Exercism

# 2. Context-Aware History
if set -q VSCODE_INJECTION
    set -gx fish_history vscode
else if set -q ZED_TERM
    set -gx fish_history zed
else
    set -gx fish_history fish
end

function fish_should_add_to_history
    string match -qr '^/mnt/Work/Downloads' -- $PWD; and return 1
    not string match -qr '^\s|mnt/Work/Downloads|SDL_VIDEODRIVER=wayland' -- $argv
end

set -gx SCCACHE_CACHE_SIZE 10G

if status is-interactive
    if set -q XDG_RUNTIME_DIR; and test -S "$XDG_RUNTIME_DIR/podman/podman.sock"
        set -gx DOCKER_HOST "unix://$XDG_RUNTIME_DIR/podman/podman.sock"
    end

    # 3. Tool Initialization
    type -q zoxide; and zoxide init fish --cmd cd | source
    if type -q starship
        starship init fish --print-full-init | source
        function starship_transient_prompt_func
            starship module character $argv
        end
        enable_transience
    end
    # fzf's Ctrl-R lists epoch seconds first; Alt-T cycles back to them or the date.
    set -g FZF_CTRL_R_OPTS --with-nth=3..
    type -q fzf; and fzf_key_bindings
    # Each fnm env prepends its own multishell; drop the ones a parent shell left.
    set -gx PATH (string match -v -- '*/fnm_multishells/*' $PATH)
    type -q fnm; and fnm env --shell=fish --use-on-cd --version-file-strategy=recursive | source

    # 5. Smart Greeting
    function fish_greeting
        test "$fish_history" = fish; and type -q fastfetch; and fastfetch
    end

    # 6. Abbreviations
    if type -q pacman
        abbr pacin 'sudo pacman -S'
        abbr pacinn 'sudo pacman -S --needed'
        abbr pacrem 'sudo pacman -Rns'
        abbr --description='Remove orphaned packages' orphans 'set -l pkgs (pacman -Qdtq); and sudo pacman -Rns $pkgs; or echo "No orphaned packages"'
        abbr mirrors 'sudo rate-mirrors --protocol https --allow-root --save /etc/pacman.d/mirrorlist --disable-comments-in-file arch'
        abbr mirrors-aur 'sudo rate-mirrors --disable-comments-in-file --protocol=https --allow-root --save /etc/pacman.d/chaotic-mirrorlist chaotic-aur'
        abbr drop-cache 'sudo paccache -rk3; and sudo pacman -Sc --noconfirm'
        function fixpacman
            if pgrep -x pacman >/dev/null
                echo "fixpacman: pacman is running; refusing to remove its database lock" >&2
                return 1
            end
            if not test -e /var/lib/pacman/db.lck
                echo "fixpacman: no stale database lock found"
                return 0
            end
            sudo rm -- /var/lib/pacman/db.lck
        end
        abbr --description='Packages by installed size' big "expac -H M '%m\t%n' | sort -h | nl"
        abbr --description='Recently installed packages' rip "expac --timefmt='%Y-%m-%d %T' '%l\t%n %v' | sort | tail -200 | nl"
    end

    abbr art 'php artisan'
    abbr gl 'git pull'
    abbr gp 'git push'
    abbr dots 'cd $DOTFILES'
    # `..` goes up one directory, each extra dot one more.
    function __multicd
        echo cd (string repeat -n (math (string length -- $argv[1]) - 1) ../)
    end
    abbr --add dotdot --regex '^\.\.+$' --function __multicd
    alias cat 'bat -pP'
    abbr copy 'cp -r'
    abbr --description='Errors from this boot' errors 'journalctl -p 3 -xb'

end
