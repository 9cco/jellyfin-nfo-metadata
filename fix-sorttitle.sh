#!/usr/bin/env bash
# Set <sorttitle> to the <title> in existing Jellyfin .nfo files, recursively.
#
# Usage: fix-sorttitle.sh [FOLDER] [--write]
#
#   FOLDER   where to look for .nfo files (default: the current folder)
#   --write  change the files (without it, only a preview is shown)
#
# Older make-nfo.sh runs gave episodes a <sorttitle> like
# "Less Is More 001 Leg Hug", which hides duplicate videos. Files without a
# <sorttitle> already sort by title and are left alone.

set -u

usage() { sed -n '2,11s/^# \{0,1\}//p' "$0"; exit "${1:-0}"; }

root="" write=0
while (( $# )); do
    case "$1" in
        --write)   write=1 ;;
        -h|--help) usage ;;
        -*)        echo "Unknown option: $1" >&2; exit 1 ;;
        *)         [[ -z "$root" ]] || { echo "Only one folder allowed (quote paths with spaces)" >&2; exit 1; }
                   root="$1" ;;
    esac
    shift
done
root="${root:-.}"
cd -- "$root" 2>/dev/null || { echo "Folder not found: $root" >&2; exit 1; }

# Print the file with every <sorttitle> line replaced by the <title> text
# (copied as is, so it stays XML-escaped). Exit 2 without a one-line <title>.
fix_sorttitle() {   # text
    awk '
        { line[NR] = $0 }
        !title_seen && match($0, /<title>.*<\/title>/) {
            title = substr($0, RSTART + 7, RLENGTH - 15); title_seen = 1
        }
        END {
            if (!title_seen) exit 2
            for (i = 1; i <= NR; i++) {
                if (match(line[i], /<sorttitle>.*<\/sorttitle>/))
                    line[i] = substr(line[i], 1, RSTART - 1) "<sorttitle>" title "</sorttitle>" substr(line[i], RSTART + RLENGTH)
                print line[i]
            }
        }' <<< "$1"
}

# List the folder once: on a network mount every extra stat is a round trip.
nfos=()
while IFS= read -r -d '' f; do
    nfos+=("${f#./}")
done < <(find . -type f -iname '*.nfo' -print0 | sort -z)

count=0 updated=0 unchanged=0 no_sort=0 failed=0
for nfo in "${nfos[@]}"; do
    (( ++count ))
    if ! text="$(cat -- "$nfo")"; then
        echo "FAILED (cannot read): $nfo" >&2
        (( ++failed ))
        continue
    fi
    if [[ "$text" != *"<sorttitle>"* ]]; then
        (( ++no_sort ))
        continue
    fi

    # Build the new file in memory, so the preview catches files we cannot change.
    if ! content="$(fix_sorttitle "$text")"; then
        echo "FAILED (no <title> found): $nfo" >&2
        (( ++failed ))
        continue
    fi
    if [[ "$content" == "$text" ]]; then
        (( ++unchanged ))
        continue
    fi

    old="$(sed -nE 's/.*<sorttitle>(.*)<\/sorttitle>.*/\1/p' <<< "$text" | head -n 1)"
    new="$(sed -nE 's/.*<sorttitle>(.*)<\/sorttitle>.*/\1/p' <<< "$content" | head -n 1)"
    echo "$nfo"
    echo "    old:    $old"
    echo "    new:    $new"

    if (( write )); then
        # Write it in one go.
        if printf '%s\n' "$content" > "$nfo"; then
            (( ++updated ))
        else
            echo "FAILED (cannot write): $nfo" >&2
            (( ++failed ))
        fi
    else
        (( ++updated ))
    fi
done

echo
if (( write )); then
    echo "Files: $count, updated: $updated, already matching: $unchanged, no sorttitle: $no_sort, failed: $failed"
else
    echo "Files: $count, would update: $updated, already matching: $unchanged, no sorttitle: $no_sort, failed: $failed"
    echo "Preview only. Add --write to change the files."
fi
(( failed == 0 ))
