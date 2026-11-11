#!/usr/bin/env bash

set -euo pipefail

MUSIC_DIR="${1:-/home/ELECTRO/Media/Music}"
COLOR_TITLE=$'\033[1;36m'
COLOR_MISSING=$'\033[1;33m'
COLOR_OK=$'\033[1;32m'
COLOR_RESET=$'\033[0m'

if [[ ! -d "$MUSIC_DIR" ]]; then
    printf 'Error: music directory not found: %s\n' "$MUSIC_DIR" >&2
    exit 1
fi

mapfile -d '' -t artist_dirs < <(
    find "$MUSIC_DIR" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -print0 | sort -z
)

total=${#artist_dirs[@]}
with_image=0
missing=()

for artist_dir in "${artist_dirs[@]}"; do
    if [[ -f "$artist_dir/folder.jpg" || -f "$artist_dir/folder.png" ]]; then
        ((with_image += 1))
    else
        missing+=("${artist_dir##*/}")
    fi
done

printf '\n%sArtist image check%s\n' "$COLOR_TITLE" "$COLOR_RESET"
printf 'Library       : %s\n' "$MUSIC_DIR"
printf 'Artists found : %d\n' "$total"
printf 'With image    : %d\n' "$with_image"
printf 'Missing image : %d\n' "${#missing[@]}"

if ((${#missing[@]})); then
    printf '\n%sMissing folder.jpg/folder.png:%s\n' "$COLOR_MISSING" "$COLOR_RESET"
    printf '  - %s\n' "${missing[@]}"
else
    printf '\n%sEvery artist folder has an image.%s\n' "$COLOR_OK" "$COLOR_RESET"
fi


