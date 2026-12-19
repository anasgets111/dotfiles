function sail
    set -l executable "$PWD/sail"
    test -x "$executable"; or set executable vendor/bin/sail
    if not test -x "$executable"
        echo "sail: no executable found in ./ or vendor/bin/" >&2
        return 1
    end
    "$executable" $argv
end

function backup --argument filename
    cp -- "$filename" "$filename.bak"
end
