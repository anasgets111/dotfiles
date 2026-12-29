-- Developer tools that `lib/dev_tools.lua` updates after the package manager.
-- Each entry has a name (shown as written, and its key in `updates_dev_tools`), what it is in a few words, the binary that must exist, and argv commands run in order until the first
-- non-zero exit. Commands resolve against the `PATH` the shell started with, and a tool the session
-- cannot see hides its row. Everything runs as the user, because `composer global update` under
-- `pkexec` would leave `~/.config/composer` owned by root.
return {
    { name = "Composer",     about = "PHP packages",               requires = "composer", run = { { "composer", "global", "update" } } },
    {
        name = "Node.js",
        about = "Runs JavaScript",
        requires = "fnm",
        -- Install the LTS and default to it, bring every installed major to its latest release for the
        -- projects pinned to it, then prune all but the two newest releases of each major: open terminals
        -- link straight to the one before.
        -- ponytail: a major stays until `fnm uninstall`, so a past LTS lingers once nothing pins it.
        run = {
            { "fnm", "install", "--use",     "lts-latest" },
            { "fnm", "default", "lts-latest" },
            {
                "bash",
                "-c",
                "fnm ls | awk '$2 ~ /^v/ { sub(/\\..*/, \"\", $2); print $2 }' | sort -u | xargs -r -n1 fnm install",
            },
            {
                "bash",
                "-c",
                "fnm ls | awk '$2 ~ /^v/ { print $2 }' | sort -Vr | awk -F. 'seen[$1]++ > 1' | xargs -r -n1 fnm uninstall",
            },
        },
    },
    -- fnm keeps npm globals per Node release, so a new release starts without mudslide; reinstall it.
    { name = "mudslide",     about = "WhatsApp from the terminal", requires = "fnm",      run = { { "npm", "i", "-g", "mudslide@latest" } } },
    { name = "pnpm globals", about = "Tools for every project",    requires = "pnpm",     run = { { "pnpm", "update", "-g" } } },
    {
        name = "Playwright",
        about = "Tests in a browser",
        requires = "playwright-cli",
        run = { { "playwright-cli", "install-browser", "chromium" } },
    },
    { name = "Bun globals",    about = "Tools installed with Bun", requires = "bun",                  run = { { "bun", "update", "-g" } } },
    { name = "uv tools",       about = "Python programs",          requires = "uv",                   run = { { "uv", "tool", "upgrade", "--all" } } },
    { name = "tldr pages",     about = "Short help pages",         requires = "tldr",                 run = { { "tldr", "--update" } } },
    { name = "Rust binaries",  about = "Programs from cargo",      requires = "cargo-install-update", run = { { "cargo", "install-update", "-a" } } },
    { name = "Rust toolchain", about = "The Rust compiler",        requires = "rustup",               run = { { "rustup", "update" } } },
}
