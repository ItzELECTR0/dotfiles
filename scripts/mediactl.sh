#!/bin/bash

# Extract cover art and normalise NFO names for the Jellyfin music library
# Usage: mediactl.sh [--dry-run] [--check-all] [--jobs N]

MUSIC_DIR="/home/ELECTRO/Media/Music"
DRY_RUN=false
CHECK_ALL=false
JOBS=4

COLOR_ARTIST='\033[1;36m'
COLOR_ALBUM='\033[1;33m'
COLOR_RESET='\033[0m'

# Argument parsing
while [[ $# -gt 0 ]]; do
    case $1 in
        --dry-run)   DRY_RUN=true ;;
        --check-all) CHECK_ALL=true ;;
        --jobs)
            # $2 must exist and be a positive integer before shifting
            [[ "${2-}" =~ ^[1-9][0-9]*$ ]] \
                || { printf 'Error: --jobs requires a positive integer\n' >&2; exit 1; }
            JOBS="$2"; shift
            ;;
        --jobs=*)
            val="${1#*=}"
            [[ "$val" =~ ^[1-9][0-9]*$ ]] \
                || { printf 'Error: --jobs= requires a positive integer\n' >&2; exit 1; }
            JOBS="$val"
            ;;
        *) printf 'Unknown argument: %s\n' "$1" >&2; exit 1 ;;
    esac
    shift
done

# Dependency checks
command -v metaflac &>/dev/null || { printf 'metaflac not found (flac package)\n' >&2; exit 1; }
command -v flock    &>/dev/null || { printf 'flock not found (util-linux)\n'      >&2; exit 1; }

# Parallel stats flock file
STATS_DIR=$(mktemp -d)

stat_inc() {
    {
        flock -x 9
        printf '%s\n' "$1" >> "$STATS_DIR/counts"
    } 9>>"$STATS_DIR/counts.lock"
}

count_stat() {
    if [[ -f "$STATS_DIR/counts" ]]; then
        grep -c "^$1$" "$STATS_DIR/counts"
    else
        echo 0
    fi
}

print_stats() {
    local cover_proc cover_skip cover_fail nfo_proc nfo_skip nfo_fail
    cover_proc=$(count_stat cover_proc)
    cover_skip=$(count_stat cover_skip)
    cover_fail=$(count_stat cover_fail)
    nfo_proc=$(count_stat nfo_proc)
    nfo_skip=$(count_stat nfo_skip)
    nfo_fail=$(count_stat nfo_fail)

    printf '\n========================================\n'
    printf 'Total checked : %s\n'   "$(count_stat total)"
    printf 'Processed     : %s\n'   "$(( cover_proc + nfo_proc ))"
    printf '  ├─ Covers   : %s\n'   "$cover_proc"
    printf '  └─ Metadata : %s\n'   "$nfo_proc"
    printf 'Skipped       : %s\n'   "$(( cover_skip + nfo_skip ))"
    printf '  ├─ Covers   : %s\n'   "$cover_skip"
    printf '  └─ Metadata : %s\n'   "$nfo_skip"
    printf 'Failed        : %s\n'   "$(( cover_fail + nfo_fail ))"
    printf '  ├─ Covers   : %s\n'   "$cover_fail"
    printf '  └─ Metadata : %s\n'   "$nfo_fail"
    printf '========================================\n'
}

# Signal / exit handlers
_INTERRUPTED=false

_on_interrupt() {
    _INTERRUPTED=true
    printf '\n\n========================================\n'
    printf 'Interrupted by user (CTRL+C)\n'
    find "$MUSIC_DIR" -name ".cover.*.tmp"        -type f -delete 2>/dev/null
    find "$MUSIC_DIR" -name ".cover_extract.lock" -type f -delete 2>/dev/null
    printf 'Cleaned up temporary files\n'
    print_stats
    rm -rf "$STATS_DIR"
    exit 130
}

_on_exit() {
    [[ "$_INTERRUPTED" == true ]] && return
    find "$MUSIC_DIR" -name ".cover_extract.lock" -type f -delete 2>/dev/null
    print_stats
    rm -rf "$STATS_DIR"
}

trap '_on_interrupt' INT
trap '_on_exit'      EXIT

# find helpers
TRASH_PRUNE=(
    ! -ipath '*/.Trash*'
    ! -ipath '*/$RECYCLE.BIN*'
    ! -iname 'RECYCLER'
)

AUDIO_RE='.*\.(flac|mp3|m4a|opus|ogg|wav|aac|wma|ape|wv)'
DISC_RE='^(disc|disk|cd)[ ._-]*[0-9]+'

# Prints artist or album for an NFO, judged by its root element.
nfo_root() {
    awk 'match($0, /^[ \t]*<(artist|album)[ \t>]/) {
             s = tolower(substr($0, RSTART, RLENGTH)); gsub(/[^a-z]/, "", s)
             print s; exit
         }' "$1" 2>/dev/null
}

# Classify by content, not depth: audio makes an album, a parent of albums
# or a folder with artist NFO makes an artist, anything else is a category.
ALBUMS=()
ARTISTS=()
declare -A ARTIST_ALBUMS

discover_library() {
    local -A is_album is_artist
    local d base album parent f
    while IFS= read -r -d '' d; do
        album="$d"
        base="${d##*/}"
        if [[ "${base,,}" =~ $DISC_RE && "${d%/*}" != "$MUSIC_DIR" ]]; then
            album="${d%/*}"
        fi
        is_album["$album"]=1
    done < <(find "$MUSIC_DIR" "${TRASH_PRUNE[@]}" -type f -regextype posix-extended \
                 -iregex "$AUDIO_RE" -printf '%h\0' | sort -zu)

    for album in "${!is_album[@]}"; do
        parent="${album%/*}"
        [[ "$parent" != "$MUSIC_DIR" ]] && is_artist["$parent"]=1
    done

    while IFS= read -r -d '' f; do
        [[ "$(nfo_root "$f")" == artist ]] && is_artist["${f%/*}"]=1
    done < <(find "$MUSIC_DIR" -mindepth 2 "${TRASH_PRUNE[@]}" -type f -iname '*.nfo' -print0)

    for d in "${!is_album[@]}"; do
        if [[ -n "${is_artist[$d]:-}" ]]; then
            printf 'Warning: %s holds audio and albums, skipping\n' "$d" >&2
            unset 'is_album[$d]' 'is_artist[$d]'
        fi
    done

    mapfile -d '' -t ALBUMS < <(printf '%s\0' "${!is_album[@]}" | sort -z)
    mapfile -d '' -t ARTISTS < <(printf '%s\0' "${!is_artist[@]}" | sort -z)

    for album in "${ALBUMS[@]}"; do
        ARTIST_ALBUMS["${album%/*}"]+="${album##*/}"$'\n'
    done
}

discover_library

# Check all mode
if [[ "$CHECK_ALL" == true ]]; then
    printf 'Listing all artists and albums...\n========================================\n'
    for artist_dir in "${ARTISTS[@]}"; do
        [[ -n "${ARTIST_ALBUMS[$artist_dir]:-}" ]] || continue
        rel="${artist_dir#"$MUSIC_DIR"/}"
        label="${artist_dir##*/}"
        [[ "$rel" == */* ]] && label+=" (${rel%/*})"
        printf "${COLOR_ARTIST}%s${COLOR_RESET}: " "$label"
        mapfile -t albums < <(printf '%s' "${ARTIST_ALBUMS[$artist_dir]}" | sort)
        for (( i=0; i<${#albums[@]}; i++ )); do
            printf "${COLOR_ALBUM}%s${COLOR_RESET}" "${albums[$i]}"
            (( i < ${#albums[@]}-1 )) && printf ', '
        done
        printf '\n'
    done
    exit 0
fi

# Gives <dir>/<kind>.nfo the right content: renames a lone matching NFO,
# repairs one that was named for the wrong kind, never overwrites.
normalize_nfo() {
    local dir="$1" kind="$2" other
    local -n _out="$3" _status="$4"
    [[ "$kind" == artist ]] && other=album || other=artist
    local target="$dir/$kind.nfo"
    local f root name target_ok=false target_blocked=false
    local -a cands=() unknown=() strays=()

    while IFS= read -r -d '' f; do
        name="${f##*/}"
        root=$(nfo_root "$f")
        if [[ "$f" == "$target" ]]; then
            if [[ "$root" == "$other" ]]; then target_blocked=true; else target_ok=true; fi
            continue
        fi
        case "$root" in
            "$kind")  cands+=("$f") ;;
            "$other") strays+=("$name") ;;
            *)        unknown+=("$f") ;;
        esac
    done < <(find "$dir" -maxdepth 1 -type f -iname '*.nfo' -print0 | sort -z)

    for name in "${strays[@]}"; do
        _out+="  ! Metadata: $name holds $other metadata, left alone\n"
    done

    if [[ "$target_ok" == true ]]; then
        for f in "${cands[@]}"; do
            _out+="  ! Metadata: ${f##*/} also holds $kind metadata, left alone\n"
        done
        _out+="  → Metadata: $kind.nfo already exists\n"
        _status=skip
        return
    elif [[ "$target_blocked" == true ]]; then
        _out+="  ✗ Metadata: FAILED: $kind.nfo holds $other metadata\n"
        _status=fail
        return
    fi

    local -a sources=("${cands[@]}")
    (( ${#sources[@]} )) || sources=("${unknown[@]}")

    if (( ${#sources[@]} == 0 )); then
        _out+="  → Metadata: No $kind NFO file found\n"
        _status=skip
    elif (( ${#sources[@]} > 1 )); then
        _out+="  ✗ Metadata: FAILED: several candidates, can't pick one\n"
        _status=fail
    elif [[ "$DRY_RUN" == true ]]; then
        _out+="  → Metadata: [DRY RUN] Would rename ${sources[0]##*/} → $kind.nfo\n"
        _status=proc
    elif mv -n -- "${sources[0]}" "$target"; then
        _out+="  → Metadata: Renamed ${sources[0]##*/} → $kind.nfo\n"
        _status=proc
    else
        _out+="  ✗ Metadata: FAILED: Could not rename ${sources[0]##*/} → $kind.nfo\n"
        _status=fail
    fi
}

process_artist() {
    local dir="$1" out='' nfo_status=''
    stat_inc total
    out+="\nChecking: $dir [artist]\n"
    normalize_nfo "$dir" artist out nfo_status
    stat_inc "nfo_${nfo_status}"
    printf '%b' "$out"
}

process_album() {
    local album_dir="$1"
    local out=''
    local cover_status=''   # proc | skip | fail
    local nfo_status=''     # proc | skip | fail

    # Per-album advisory lock
    local lock_file="$album_dir/.cover_extract.lock"
    exec {lock_fd}<>"$lock_file"
    if ! flock -n "$lock_fd"; then
        exec {lock_fd}>&-
        return # silently skip
    fi

    stat_inc total
    out+="\nChecking: $album_dir\n"

    # cover
    if [[ -f "$album_dir/folder.jpg" ]]; then
        out+="  → Cover   : Skipped (folder.jpg already exists)\n"
        cover_status=skip

    elif [[ -f "$album_dir/cover.jpg" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            out+="  → Cover   : [DRY RUN] Would rename cover.jpg → folder.jpg\n"
        else
            mv -- "$album_dir/cover.jpg" "$album_dir/folder.jpg"
            out+="  → Cover   : Renamed cover.jpg → folder.jpg\n"
        fi
        cover_status=proc

    elif [[ -f "$album_dir/folder.png" ]]; then
        out+="  → Cover   : Skipped (folder.png already exists)\n"
        cover_status=skip

    elif [[ -f "$album_dir/cover.png" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            out+="  → Cover   : [DRY RUN] Would rename cover.png → folder.png\n"
        else
            mv -- "$album_dir/cover.png" "$album_dir/folder.png"
            out+="  → Cover   : Renamed cover.png → folder.png\n"
        fi
        cover_status=proc

    else
        # FLAC extraction
        local flac_file
        flac_file=$(find "$album_dir" -type f -name '*.flac' -print -quit)

        if [[ -z "$flac_file" ]]; then
            out+="  → Cover   : Skipped (no FLAC files found)\n"
            cover_status=skip
        else
            # Read the MIME type from the FLAC picture block metadata
            local mime
            mime=$(metaflac --list --block-type=PICTURE "$flac_file" 2>/dev/null \
                   | awk '/MIME type:/ { print $NF; exit }')

            if [[ -z "$mime" ]]; then
                out+="  → Cover   : Skipped (no embedded picture in ${flac_file##*/})\n"
                cover_status=skip

            elif [[ "$DRY_RUN" == true ]]; then
                out+="  → Cover   : [DRY RUN] Would extract $mime from ${flac_file##*/}\n"
                cover_status=proc

            else
                local dest
                case "$mime" in
                    image/png) dest="$album_dir/folder.png" ;;
                    *)         dest="$album_dir/folder.jpg" ;;
                esac

                local tmp_file
                if ! tmp_file=$(mktemp "$album_dir/.cover.XXXXXX.tmp" 2>/dev/null); then
                    out+="  ✗ Cover   : FAILED: Could not create temp file in $album_dir\n"
                    cover_status=fail

                elif metaflac --export-picture-to="$tmp_file" "$flac_file" 2>/dev/null \
                     && [[ -s "$tmp_file" ]]; then
                    # Check that $tmp_file is gone to confirm the rename happened.
                    if mv -n -- "$tmp_file" "$dest"; then
                        out+="  ✓ Cover   : Extracted as ${dest##*/} ($mime)\n"
                        cover_status=proc
                    else
                        rm -f "$tmp_file"
                        out+="  → Cover   : Skipped (destination appeared between check and write)\n"
                        cover_status=skip
                    fi
                else
                    rm -f "$tmp_file"
                    out+="  ✗ Cover   : FAILED: metaflac could not extract picture\n"
                    cover_status=fail
                fi
            fi
        fi
    fi

    # metadata
    normalize_nfo "$album_dir" album out nfo_status

    # Stats
    stat_inc "cover_${cover_status}"
    stat_inc "nfo_${nfo_status}"

    exec {lock_fd}>&-   # release per-album advisory lock
    printf '%b' "$out"  # single write output from parallel workers stays coherent
}

export -f process_album process_artist normalize_nfo nfo_root stat_inc
export STATS_DIR DRY_RUN

# Main loop
[[ "$DRY_RUN" == true ]] && printf 'DRY RUN MODE | No files will be modified\n'
printf 'Starting cover art extraction...\nScanning : %s\nJobs     : %s\n' \
    "$MUSIC_DIR" "$JOBS"
printf -- '----------------------------------------\n'

{
    for dir in "${ARTISTS[@]}"; do printf '%s\0%s\0' artist "$dir"; done
    for dir in "${ALBUMS[@]}";  do printf '%s\0%s\0' album  "$dir"; done
} | xargs -0 -P "$JOBS" -n 2 bash -c \
    'if [[ $1 == artist ]]; then process_artist "$2"; else process_album "$2"; fi' _

printf '\nExtraction complete!'
