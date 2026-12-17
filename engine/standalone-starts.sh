#!/usr/bin/env bash
# Sourced by view.sh after building the CLI. Recipe inputs are compiled
# into that executable, so changing a rule or example invalidates the pair.
prepare_starts() {
    local park=$1 cache=$2 key
    key=$(sha256sum < "$park")
    cache="$cache/${key%% *}"
    mkdir -p "$cache"
    (
        local work recipe
        work=$(mktemp -d "$cache/.new.XXXXXXXX")
        trap 'rm -rf -- "$work"' EXIT
        for recipe in starter showcase; do
            if [[ $recipe == starter && -n ${PARK_STARTER:-} ]] ||
               [[ $recipe == showcase && -n ${PARK_SHOWCASE:-} ]]; then continue; fi
            if [[ ! -s $cache/$recipe.save ]]; then
                "$park" "$recipe" --save "$work/$recipe.save" >&2
                mv -f -- "$work/$recipe.save" "$cache/$recipe.save"
            fi
        done
    )
    export PARK_STARTER="${PARK_STARTER:-$cache/starter.save}"
    export PARK_SHOWCASE="${PARK_SHOWCASE:-$cache/showcase.save}"
}
