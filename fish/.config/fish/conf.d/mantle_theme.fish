# Mantle's wallpaper colours (`themes/mantle.theme`). app_colours.lua sends SIGURG after rewriting it:
# fish ignores SIGURG by default, so scripts and shells without this handler are untouched.
status is-interactive; or return
function __mantle_theme --on-signal SIGURG
    # Missing until Mantle's first run.
    test -f $__fish_config_dir/themes/mantle.theme; and fish_config theme choose mantle
end
__mantle_theme
