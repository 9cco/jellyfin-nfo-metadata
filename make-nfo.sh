#!/usr/bin/env bash
# Create Jellyfin .nfo files for videos, recursively.
#
# Usage: make-nfo.sh [FOLDER] [--tags "beach,family"] [--actor NAME] [--studio NAME] [--write] [--force]
#
#   FOLDER    where to look for videos (default: the current folder)
#   --tags    comma-separated tags added to every .nfo file (made kebab-case)
#   --actor   actor for every file (default: the actor folder, see below)
#   --studio  studio for every file, also added as a kebab-case tag (default: none)
#   --write   create the files (without it, only a preview is shown)
#   --force   overwrite .nfo files that already exist
#
# Each video also gets its actors as kebab-case tags ("Fred Hatt" -> "fred-hatt"),
# and its season folder as a tag ("s21-Suspensions" -> "s21-suspensions").
#
# The actor is the folder right below the first folder whose name starts
# with "shibari" (any case, e.g. "shibari/" or "Shibari-Study/"; else, the
# first folder below FOLDER). "A and B" gives two actors; a folder named
# "Unknown" gives none. Each "video.ext" gets "video.nfo"
# next to it, which Jellyfin picks up on the next library scan.

set -u

SITE_SUFFIX="shibari-study"  # removed from the end of filenames ("Title - Actor - shibari-study")
ACTOR_BASE="shibari"      # actor folders live directly inside the first folder starting with this
NO_ACTOR_FOLDER="Unknown"

usage() { sed -n '2,21s/^# \{0,1\}//p' "$0"; exit "${1:-0}"; }

root="" tags_arg="" actor_arg="" studio="" write=0 force=0
while (( $# )); do
    case "$1" in
        --tags|--actor|--studio)
                    [[ $# -ge 2 ]] || { echo "$1 needs a value" >&2; exit 1; }
                    case "$1" in
                        --tags)   tags_arg="$2" ;;
                        --actor)  actor_arg="$2" ;;
                        --studio) studio="$2" ;;
                    esac
                    shift ;;
        --tags=*)   tags_arg="${1#*=}" ;;
        --actor=*)  actor_arg="${1#*=}" ;;
        --studio=*) studio="${1#*=}" ;;
        --write)    write=1 ;;
        --force)    force=1 ;;
        -h|--help)  usage ;;
        -*)         echo "Unknown option: $1" >&2; exit 1 ;;
        *)          [[ -z "$root" ]] || { echo "Only one folder allowed (quote paths with spaces)" >&2; exit 1; }
                    root="$1" ;;
    esac
    shift
done
root="${root:-.}"
cd -- "$root" 2>/dev/null || { echo "Folder not found: $root" >&2; exit 1; }
abs_root="$(pwd -P)"

trim()   { sed -E 's/^[[:space:]　]+//; s/[[:space:]　]+$//; s/[[:space:]]{2,}/ /g' <<< "$1"; }
xml()    { sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g' <<< "$1"; }
kebab()  { sed -E 's/[^[:alnum:]]+/-/g; s/^-+//; s/-+$//' <<< "${1,,}"; }
# "e01-Leg-Hug" style names use hyphens for spaces; "-|-" is a separator.
dehyph() { sed -E 's/-+\|-+/ | /g; s/-+/ /g' <<< "$1"; }

add_tags() {   # array-name names...: append kebab-case tags, no duplicates
    local -n list="$1"; shift
    local t
    for t in "$@"; do
        t="$(kebab "$t")"
        [[ -z "$t" || " ${list[*]} " == *" $t "* ]] || list+=("$t")
    done
}

# Tags shared by every video: studio tag first, then --tags.
tags=()
IFS=',' read -r -a extra <<< "$tags_arg"
add_tags tags "$studio" "${extra[@]}"

make_nfo() {   # title sorttitle date actors(newline-separated)
    printf '<?xml version="1.0" encoding="utf-8" standalone="yes"?>\n<movie>\n'
    printf '  <title>%s</title>\n' "$(xml "$1")"
    [[ -z "$2" ]] || printf '  <sorttitle>%s</sorttitle>\n' "$(xml "$2")"
    printf '  <plot></plot>\n'
    [[ -z "$3" ]] || printf '  <premiered>%s</premiered>\n  <year>%s</year>\n' "$3" "${3:0:4}"
    [[ -z "$studio" ]] || printf '  <studio>%s</studio>\n' "$(xml "$studio")"
    local a
    while IFS= read -r a; do   # Jellyfin only reads actors with a <name> child
        [[ -z "$a" ]] || printf '  <actor>\n    <name>%s</name>\n    <type>Actor</type>\n  </actor>\n' "$(xml "$a")"
    done <<< "$4"
    (( ${#video_tags[@]} == 0 )) || printf '  <tag>%s</tag>\n' "${video_tags[@]}"
    printf '</movie>\n'
}

# List the folder once: on a network mount every extra stat is a round trip.
videos=()
declare -A have_nfo=()
while IFS= read -r -d '' f; do
    f="${f#./}"
    case "${f,,}" in
        *.nfo) have_nfo["$f"]=1 ;;
        *)     videos+=("$f") ;;
    esac
done < <(find . -type f \( -iname '*.nfo' -o -iname '*.mkv' -o -iname '*.mp4' -o -iname '*.avi' \
    -o -iname '*.webm' -o -iname '*.m4v' -o -iname '*.mov' \) -print0 | sort -z)

count=0 written=0 skipped=0 failed=0
for file in "${videos[@]}"; do
    (( ++count ))
    nfo="${file%.*}.nfo"
    if [[ -n "${have_nfo[$nfo]:-}" ]] && (( ! force )); then
        echo "SKIPPED (exists): $nfo"
        (( ++skipped ))
        continue
    fi

    # Actor folder: the one right below ACTOR_BASE, else the first one below FOLDER.
    full="$abs_root/$file"
    lower="${full,,}"
    if [[ "$lower" == */"$ACTOR_BASE"*/*/* ]]; then
        lower="${lower#*/"$ACTOR_BASE"*/}"
        rest="${full:${#full}-${#lower}}"
    else
        rest="$file"
    fi
    actor_dir=""
    [[ "$rest" == */* ]] && actor_dir="$(trim "${rest%%/*}")"
    parent="${full%/*}"; parent="$(trim "${parent##*/}")"

    if [[ -n "$actor_arg" ]]; then
        actors="$actor_arg"
    elif [[ -z "$actor_dir" || "$actor_dir" == "$NO_ACTOR_FOLDER" ]]; then
        actors=""
    else
        actors="$(sed -E 's/[[:space:]]+(and|&)[[:space:]]+|[[:space:]]*,[[:space:]]*/\n/g' <<< "$actor_dir")"
    fi

    name="${file##*/}"; name="$(trim "${name%.*}")"

    # Drop the site name, then video ids: "[ce7YnNFc_AA]", "[236955731]", "_FhDmrpbQVPY_320x240".
    shopt -s nocasematch
    [[ "$name" =~ ^(.*[^[:space:]-])[[:space:]]*-[[:space:]]*$SITE_SUFFIX$ ]] && name="${BASH_REMATCH[1]}"
    shopt -u nocasematch
    [[ "$name" =~ ^(.*[^[:space:]])[[:space:]]*\[[A-Za-z0-9_-]{8,}\]$ ]] && name="${BASH_REMATCH[1]}"
    [[ "$name" =~ ^(.*[^_])_[A-Za-z0-9_-]{11}_[0-9]+x[0-9]+$ ]] && name="${BASH_REMATCH[1]}"

    # Drop a trailing date (with optional time) and keep it as the release date.
    date=""
    if [[ "$name" =~ ^(.*[^[:space:]-])[[:space:]-]+([0-9]{4}-[0-9]{2}-[0-9]{2})([[:space:]_T][0-9]{2}[-:.][0-9]{2}[-:.][0-9]{2})?$ ]]; then
        name="${BASH_REMATCH[1]}"
        date="${BASH_REMATCH[2]}"
    fi

    # Drop a trailing " - Actor" when it names the actor folder ("Kinoko" in "Hajime Kinoko").
    if [[ "$name" == *" - "* && -n "$actor_dir" ]]; then
        last="$(trim "${name##*" - "}")"
        [[ -n "$last" && " ${actor_dir,,} " == *" ${last,,} "* ]] && name="$(trim "${name%" - "*}")"
    fi

    # Episode numbers: "e03-Nerve-Anatomy" or "10. Chokushin". Keep the order
    # in <sorttitle>, grouped by season folder ("s05-Less-Is-More") or actor.
    title="$name" sorttitle=""
    if [[ "$name" =~ ^[eE]([0-9]+)[-[:space:]]+(.+)$ ]]; then
        num="${BASH_REMATCH[1]}"; title="$(trim "$(dehyph "${BASH_REMATCH[2]}")")"
    elif [[ "$name" =~ ^([0-9]+)\.[[:space:]]*(.+)$ ]]; then
        num="${BASH_REMATCH[1]}"; title="$(trim "${BASH_REMATCH[2]}")"
    else
        num=""
    fi
    if [[ -n "$num" ]]; then
        group="${actor_dir:-$parent}"
        [[ "$parent" =~ ^[sS][0-9]+-+(.+)$ ]] && group="$(trim "$(dehyph "${BASH_REMATCH[1]}")")"
        sorttitle="$group $(printf '%03d' "$((10#$num))") $title"
    fi

    video_tags=("${tags[@]}")
    mapfile -t actor_list <<< "$actors"
    add_tags video_tags "${actor_list[@]}"
    [[ "$parent" =~ ^[sS][0-9]{2}- ]] && add_tags video_tags "$parent"
    tag_list="$(printf '%s, ' "${video_tags[@]}")"; tag_list="${tag_list%, }"

    echo "$nfo"
    echo "    title:  $title"
    [[ -z "$sorttitle" ]] || echo "    sort:   $sorttitle"
    echo "    actor:  ${actors:-(none)}" | sed '2,$s/^/            /'
    [[ -z "$date" ]] || echo "    date:   $date"
    echo "    tags:   ${tag_list:-(none)}"

    if (( write )); then
        # Build the file in memory and write it in one go.
        content="$(make_nfo "$title" "$sorttitle" "$date" "$actors")"
        if printf '%s\n' "$content" > "$nfo"; then
            (( ++written ))
        else
            echo "FAILED: $nfo" >&2
            (( ++failed ))
        fi
    fi
done

echo
echo "Studio: ${studio:-(none)}"
echo "Videos: $count, skipped: $skipped, written: $written, failed: $failed"
(( write )) || echo "Preview only. Add --write to create the files."
(( failed == 0 ))
