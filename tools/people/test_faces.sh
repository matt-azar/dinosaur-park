#!/usr/bin/env bash
# Run after import. Rebuild twice from the pre-paint masks, then check rejection
# of a painted source, an output alias and a bad last input without partial writes.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export XDG_DATA_HOME="$work/data" XDG_CACHE_HOME="$work/cache" XDG_CONFIG_HOME="$work/config"
git archive d6b17dd assets/people | tar -x -C "$work" --wildcards 'assets/people/*_skin.png'
src=$work/assets/people
# Use a project without game autoloads. Test the ordinary destination on
# copies too, including a swapped mesh that must stop the entire batch.
project=$work/project
mkdir -p "$project/assets" "$project/.godot"
touch "$project/project.godot"
cp -r assets/people "$project/assets/"
ln -s "$PWD/shaders" "$PWD/tools" "$project/"
ln -s "$PWD/.godot/imported" "$PWD/.godot/uid_cache.bin" "$project/.godot/"
bake() {
	timeout 60 godot --headless --path "$project" --script tools/people/faces.gd -- "$@"
}
bake "$src" "$work/one"
bake "$src" "$work/two"
diff -qr "$work/one" "$work/two"
cp "$src/polo_skin.png" "$project/assets/people/polo_skin.png"
bake "$src"
masks=("$work/one/"*_skin.png)
[[ ${#masks[@]} == 12 ]]
for mask in "${masks[@]}"; do
	cmp "$mask" "assets/people/${mask##*/}"
	cmp "$mask" "$project/assets/people/${mask##*/}"
	test -s "${mask%_skin.png}_front.png"
done

reject() {
	local code=0
	bake "$1" "$2" > "$work/log" 2>&1 || code=$?
	if [[ $code != 1 ]] || ! grep -Fq "$3" "$work/log"; then
		cat "$work/log"
		exit 1
	fi
}
reject "$project/assets/people" "$work/bad" "original masks outside"
reject "$src" "$src" "new directory"
reject "$work/one" "$work/bad" "polo_skin.png"
cp "$src/cardigan_skin.png" "$work/cardigan.png"
cp "$src/polo_skin.png" "$src/cardigan_skin.png"
reject "$src" "$work/bad" "cardigan_skin.png"
mv "$work/cardigan.png" "$src/cardigan_skin.png"
cp "$project/assets/people/"{polo,cardigan}.res
reject "$src" "$work/bad" "cardigan.res"
[[ ! -e $work/bad ]]
echo "FACES PASS"
