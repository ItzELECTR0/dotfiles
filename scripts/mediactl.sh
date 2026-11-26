#!/bin/bash

# Extract cover art and normalise NFO and track names for the Jellyfin music library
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
        printf '%s %s\n' "$1" "${2:-1}" >> "$STATS_DIR/counts"
    } 9>>"$STATS_DIR/counts.lock"
}

count_stat() {
    if [[ -f "$STATS_DIR/counts" ]]; then
        awk -v k="$1" '$1 == k { s += $2 } END { print s + 0 }' "$STATS_DIR/counts"
    else
        echo 0
    fi
}

print_stats() {
    local kind status
    local -A n
    for kind in cover nfo track; do
        for status in proc skip fail; do
            n[${kind}_$status]=$(count_stat "${kind}_$status")
        done
    done

    printf '\n========================================\n'
    printf 'Total checked : %s\n'   "$(count_stat total)"
    for status in proc skip fail; do
        case $status in
            proc) printf 'Processed     : ' ;;
            skip) printf 'Skipped       : ' ;;
            fail) printf 'Failed        : ' ;;
        esac
        printf '%s\n' "$(( n[cover_$status] + n[nfo_$status] + n[track_$status] ))"
        printf '  ├─ Covers   : %s\n'   "${n[cover_$status]}"
        printf '  ├─ Metadata : %s\n'   "${n[nfo_$status]}"
        printf '  └─ Tracks   : %s\n'   "${n[track_$status]}"
    done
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

AUDIO_EXTS='flac|mp3|m4a|opus|ogg|wav|aac|wma|ape|wv'
AUDIO_RE=".*\.($AUDIO_EXTS)"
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

# Fills track, disc and title from the file's tags; numbers lose any "/total".
read_tags() {
    local -n _tr="$2" _di="$3" _ti="$4"
    local raw='' line key
    _tr='' _di='' _ti=''
    if [[ "${1,,}" == *.flac ]]; then
        raw=$(metaflac --show-tag=TRACKNUMBER --show-tag=DISCNUMBER --show-tag=TITLE "$1" 2>/dev/null)
    elif command -v ffprobe &>/dev/null; then
        raw=$(ffprobe -v error -of default=nw=1 -select_streams a:0 \
              -show_entries format_tags=track,disc,title:stream_tags=track,disc,title "$1" 2>/dev/null)
    fi
    while IFS= read -r line; do
        line="${line#TAG:}"
        key="${line%%=*}"
        case "${key,,}" in
            track|tracknumber) _tr="${_tr:-${line#*=}}" ;;
            disc|discnumber)   _di="${_di:-${line#*=}}" ;;
            title)             _ti="${_ti:-${line#*=}}" ;;
        esac
    done <<< "$raw"
    _tr="${_tr%%/*}" _di="${_di%%/*}"
    [[ "$_tr" =~ ^[0-9]+$ ]] && _tr=$((10#$_tr)) || _tr=''
    [[ "$_di" =~ ^[0-9]+$ ]] && _di=$((10#$_di)) || _di=''
}

# Splits a name into disc, track and title. The number is strong when a real
# separator follows it and weak when only spaces do.
parse_track_name() {
    local -n _pd="$2" _pn="$3" _pt="$4" _ps="$5"
    local sep='([ ]*-[ ]+|[ ]+-[ ]*|[ ]*[.)_][ ]*|[ ]+)' cut
    _pd='' _pn='' _pt="$1" _ps=none
    if [[ "$1" =~ ^([0-9]{1,2})[-.]([0-9]{1,3})$sep(.+)$ ]]; then
        _pd=$((10#${BASH_REMATCH[1]})) _pn=$((10#${BASH_REMATCH[2]}))
        cut="${BASH_REMATCH[3]}" _pt="${BASH_REMATCH[4]}"
    elif [[ "$1" =~ ^([0-9]{1,3})$sep(.+)$ ]]; then
        _pn=$((10#${BASH_REMATCH[1]})) cut="${BASH_REMATCH[2]}" _pt="${BASH_REMATCH[3]}"
    else
        return
    fi
    [[ "$cut" == *[!\ ]* ]] && _ps=strong || _ps=weak
}

same_title() {
    local a="$1" b="$2"
    [[ "$a" =~ ^(.*[^.])\.*$ ]] && a="${BASH_REMATCH[1]}"
    [[ "$b" =~ ^(.*[^.])\.*$ ]] && b="${BASH_REMATCH[1]}"
    [[ -n "$a" && "$a" == "$b" ]]
}

# Works out the number, disc and title a track's name should carry, or why it can't.
resolve_track() {
    local file="$1" stem="$2" single="$3" artist="$4" album="$5"
    local -n _rn="$6" _rd="$7" _rt="$8" _re="$9"
    local name="$stem" tr='' di='' ti='' pd pn pt ps p base dots want
    _rn='' _rd='' _rt="$stem" _re=''

    if [[ "$stem" =~ ^(0[0-9]|[1-9][0-9]+)\ -\ ([^ ].*)$ ]]; then
        _rn=$((10#${BASH_REMATCH[1]})) _rt="${BASH_REMATCH[2]}"
        [[ "$stem" == *. ]] && read_tags "$file" tr di ti
    else
        read_tags "$file" tr di ti
        parse_track_name "$name" pd pn pt ps
        for p in "$artist - $album - " "$artist - "; do
            [[ "$ps" == none && "$stem" == "$p"* ]] || continue
            name="${stem#"$p"}"
            parse_track_name "$name" pd pn pt ps
        done

        # A number followed only by a space counts when the tags back it up.
        if [[ "$ps" == weak ]] && { [[ "$pn" != "$tr" ]] \
                || [[ -n "$pd" && -n "$di" && "$pd" != "$di" ]] \
                || same_title "$ti" "$name"; }; then
            ps=none
        fi

        case "$ps" in
            strong|weak)
                if [[ -n "$tr" && "$tr" != "$pn" ]]; then
                    _re="the name says track $pn but the tag says $tr"; return
                elif [[ -n "$pd" && -n "$di" && "$di" != "$pd" ]]; then
                    _re="the name says disc $pd but the tag says $di"; return
                fi
                _rn=$pn _rd=$pd _rt=$pt
                ;;
            none)
                if [[ "$single" == true ]]; then
                    :
                elif [[ -z "$tr" ]]; then
                    _re="no track number in the name or tags"; return
                elif [[ "$stem" =~ ^0*$tr[^0-9] ]] && ! same_title "$ti" "$stem"; then
                    _re="can't tell where the track number ends"; return
                else
                    _rn=$tr
                fi
                ;;
        esac
    fi

    # The extension's dot doubles as the title's last one: "PRIDE." is PRIDE.flac
    # and "So Far..." is So Far...flac, so the run before the extension loses one.
    if [[ "$_rt" =~ ^(.*[^.])(\.+)$ ]]; then
        base="${BASH_REMATCH[1]}" dots=$(( ${#BASH_REMATCH[2]} + 1 ))
        if [[ "$ti" =~ [^.](\.*)$ ]]; then
            want=${#BASH_REMATCH[1]}
            (( want )) || want=1
        else
            # Untagged titles end in nothing, a full stop or an ellipsis, so an even run has a spare.
            want=$(( dots % 2 ? dots : dots - 1 ))
        fi
        printf -v dots '%*s' $(( want - 1 )) ''
        _rt="$base${dots// /.}"
    fi
}

# Moves a track and its same-named sidecars (.lrc, .txt, ...) without overwriting.
move_track() {
    local dir="$1" stem="$2" ext="$3" dst_dir="$4" new="$5" album_dir="$6"
    local -n _mout="$7"
    local s x i extra=''
    local -a from=() to=()
    local shown_from="${dir#"$album_dir"}/$stem.$ext" shown_to="${dst_dir#"$album_dir"}/$new.$ext"
    shown_from="${shown_from#/}" shown_to="${shown_to#/}"

    for s in "$dir/$stem".*; do
        x="${s#"$dir/$stem".}"
        [[ -f "$s" && "$x" =~ ^[[:alnum:]]+$ ]] || continue
        [[ "$x" != "$ext" && "${x,,}" =~ ^($AUDIO_EXTS)$ ]] && continue
        from+=("$s") to+=("$dst_dir/$new.$x")
        [[ "$x" != "$ext" ]] && extra+=" .$x"
    done

    for i in "${!to[@]}"; do
        if [[ -e "${to[i]}" || -L "${to[i]}" ]]; then
            _mout+="  ✗ Tracks  : FAILED: $shown_from: ${to[i]##*/} already exists\n"
            return 1
        fi
    done

    if [[ "$DRY_RUN" == true ]]; then
        _mout+="  → Tracks  : [DRY RUN] Would rename $shown_from → $shown_to${extra:+ (+$extra)}\n"
        return 0
    fi

    if ! mkdir -p -- "$dst_dir"; then
        _mout+="  ✗ Tracks  : FAILED: Could not create ${dst_dir##*/}\n"
        return 1
    fi
    for i in "${!from[@]}"; do
        if ! mv -n -- "${from[i]}" "${to[i]}" || [[ -e "${from[i]}" ]]; then
            _mout+="  ✗ Tracks  : FAILED: Could not rename ${from[i]##*/} → ${to[i]##*/}\n"
            return 1
        fi
    done
    _mout+="  → Tracks  : Renamed $shown_from → $shown_to${extra:+ (+$extra)}\n"
}

# Brings track names to "NN - title.ext". Singles may stay bare, and tracks
# with a disc prefix move into Disc N folders when one folder mixes discs.
process_tracks() {
    local album_dir="$1"
    local -n _tout="$2"
    local artist="${album_dir%/*}" album="${album_dir##*/}"
    artist="${artist##*/}"
    local d f e i b fd rel new dst num disc title err
    local single=false split=false has_disc_dirs=false proc=0 skip=0 fail=0
    local -a dirs=("$album_dir") t_dir=() t_name=() r_num=() r_disc=() r_title=() r_err=()
    local -A discs=()

    for d in "$album_dir"/*/; do
        d="${d%/}" b="${d##*/}"
        [[ -d "$d" && "${b,,}" =~ $DISC_RE ]] || continue
        dirs+=("$d")
        has_disc_dirs=true
    done

    for d in "${dirs[@]}"; do
        for f in "$d"/*.*; do
            e="${f##*.}"
            [[ -f "$f" && "${e,,}" =~ ^($AUDIO_EXTS)$ ]] || continue
            t_dir+=("$d") t_name+=("${f##*/}")
        done
    done
    (( ${#t_name[@]} == 1 )) && single=true

    for i in "${!t_name[@]}"; do
        resolve_track "${t_dir[i]}/${t_name[i]}" "${t_name[i]%.*}" "$single" "$artist" "$album" \
            num disc title err
        r_num[i]=$num r_disc[i]=$disc r_title[i]=$title r_err[i]=$err
        [[ "${t_dir[i]}" == "$album_dir" && -n "$disc" ]] && discs[$disc]=1
    done
    if (( ${#discs[@]} > 1 )) || [[ "$has_disc_dirs" == true && ${#discs[@]} -gt 0 ]]; then
        split=true
    fi

    for i in "${!t_name[@]}"; do
        d="${t_dir[i]}" f="${t_name[i]}" dst="${t_dir[i]}"
        rel="${d#"$album_dir"}/$f" rel="${rel#/}"
        if [[ -n "${r_err[i]}" ]]; then
            _tout+="  ✗ Tracks  : FAILED: $rel: ${r_err[i]}\n"
            (( ++fail ))
            continue
        fi

        if [[ -n "${r_disc[i]}" && "$d" != "$album_dir" ]]; then
            fd=''
            [[ "${d##*/}" =~ ([0-9]+) ]] && fd=$((10#${BASH_REMATCH[1]}))
            if [[ "$fd" != "${r_disc[i]}" ]]; then
                _tout+="  ✗ Tracks  : FAILED: $rel: the name says disc ${r_disc[i]}\n"
                (( ++fail ))
                continue
            fi
        elif [[ -n "${r_disc[i]}" && "$split" == true ]]; then
            dst="$album_dir/Disc ${r_disc[i]}"
        fi

        if [[ -n "${r_num[i]}" ]]; then
            printf -v new '%02d - %s' "${r_num[i]}" "${r_title[i]}"
        else
            new="${r_title[i]}"
        fi

        if [[ "$dst" == "$d" && "$new" == "${f%.*}" ]]; then
            (( ++skip ))
        elif move_track "$d" "${f%.*}" "${f##*.}" "$dst" "$new" "$album_dir" _tout; then
            (( ++proc ))
        else
            (( ++fail ))
        fi
    done

    (( proc + fail )) || _tout+="  → Tracks  : All $skip names follow the convention\n"
    stat_inc track_proc "$proc"
    stat_inc track_skip "$skip"
    stat_inc track_fail "$fail"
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

    process_tracks "$album_dir" out

    # Stats
    stat_inc "cover_${cover_status}"
    stat_inc "nfo_${nfo_status}"

    exec {lock_fd}>&-   # release per-album advisory lock
    printf '%b' "$out"  # single write output from parallel workers stays coherent
}

export -f process_album process_artist normalize_nfo nfo_root stat_inc \
    process_tracks resolve_track parse_track_name read_tags same_title move_track
export STATS_DIR DRY_RUN AUDIO_EXTS DISC_RE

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
