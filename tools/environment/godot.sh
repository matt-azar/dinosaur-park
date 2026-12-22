#!/usr/bin/env bash
# Install Godot 4.7 as ~/.local/bin/godot when no `godot` is on PATH. Linux
# x86-64. The download is kept in the project's tool cache if there is one.
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
command -v godot >/dev/null 2>&1 && exit 0
[[ $(uname -sm) == "Linux x86_64" ]] || { echo "godot.sh: install Godot 4.7 and put it on PATH as godot" >&2; exit 1; }
name=Godot_v4.7-stable_linux.x86_64
sum=b639ca9c1ddea39bb3df89bd5283a51ca6047467abe6b25e9436566f2b2082ede633025073989ecf39c7d5d3c2493d80ea13e3af6dd5e261bbf89e462d6d2214
if [[ -d /mnt/project-files/ && -w /mnt/project-files/ ]]; then cache=/mnt/project-files/tool-cache; else cache=$HOME/.cache/dinopark; fi
mkdir -p "$cache" "$HOME/.local/bin" "$HOME/.local/opt/godot-4.7"
zip="$cache/$name.zip"
if [[ ! -s $zip ]]; then
	part="$(mktemp "$cache/$name.XXXXXX")"
	curl -fsSL --retry 4 -o "$part" "https://github.com/godotengine/godot/releases/download/4.7-stable/$name.zip"
	mv -f "$part" "$zip"
fi
echo "$sum  $zip" | sha512sum -c --quiet - || { echo "godot.sh: $zip does not match its checksum" >&2; exit 1; }
unzip -oq "$zip" -d "$HOME/.local/opt/godot-4.7"
chmod +x "$HOME/.local/opt/godot-4.7/$name"
ln -sfn "$HOME/.local/opt/godot-4.7/$name" "$HOME/.local/bin/godot"
echo "Installed Godot 4.7 as $HOME/.local/bin/godot" >&2
