#!/usr/bin/env bash
# Add tags to existing Jellyfin .nfo files, recursively.
#
# Usage: tag-nfo.sh [FOLDER] --tags "beach,family" [--write]
#
#   FOLDER   where to look for .nfo files (default: the current folder)
#   --tags   comma-separated tags to add (made kebab-case)
#   --write  change the files (without it, only a preview is shown)
#
# Tags a file already has are left alone. New tags go after the file's last
# <tag>, or before its closing tag (e.g. </movie>) when it has none.

set -u

usage() { sed -n '2,12s/^# \{0,1\}//p' "$0"; exit "${1:-0}"; }

root="" tags_arg="" write=0
while (( $# )); do
    case "$1" in
        --tags)    [[ $# -ge 2 ]] || { echo "--tags needs a value" >&2; exit 1; }
                   tags_arg="$2"; shift ;;
        --tags=*)  tags_arg="${1#*=}" ;;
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

kebab() { sed -E 's/[^[:alnum:]]+/-/g; s/^-+//; s/-+$//' <<< "${1,,}"; }

tags=()
IFS=',' read -r -a extra <<< "$tags_arg"
for t in "${extra[@]}"; do
    t="$(kebab "$t")"
    [[ -z "$t" || " ${tags[*]} " == *" $t "* ]] || tags+=("$t")
done
(( ${#tags[@]} )) || { echo "No tags given (use --tags \"a,b\")" >&2; usage 1; }

# Print the file with the new tags (one per argument) inserted, or fail if
# there is nowhere sensible to put them.
insert_tags() {   # text tags...
    local text="$1"; shift
    awk -v new="$(printf '%s\n' "$@")" '
        { line[NR] = $0 }
        /<\/tag>/ { last_tag = NR }
        /^[[:space:]]*<\/[^>]+>[[:space:]]*$/ { last_close = NR }
        END {
            # Insert after line "at": the last <tag>, else just before the closing tag.
            if (last_tag) { at = last_tag; indent = line[at]; sub(/[^[:space:]].*$/, "", indent) }
            else if (last_close > 1) { at = last_close - 1; indent = "  " }
            else exit 1
            n = split(new, add, "\n")
            for (i = 1; i <= NR; i++) {
                print line[i]
                if (i == at) for (j = 1; j <= n; j++) if (add[j] != "") print indent "<tag>" add[j] "</tag>"
            }
        }' <<< "$text"
}

# List the folder once: on a network mount every extra stat is a round trip.
nfos=()
while IFS= read -r -d '' f; do
    nfos+=("${f#./}")
done < <(find . -type f -iname '*.nfo' -print0 | sort -z)

count=0 updated=0 unchanged=0 failed=0
for nfo in "${nfos[@]}"; do
    (( ++count ))
    if ! text="$(cat -- "$nfo")"; then
        echo "FAILED (cannot read): $nfo" >&2
        (( ++failed ))
        continue
    fi

    missing=()
    for t in "${tags[@]}"; do
        grep -qF "<tag>$t</tag>" <<< "$text" || missing+=("$t")
    done
    if (( ! ${#missing[@]} )); then
        (( ++unchanged ))
        continue
    fi

    # Build the new file in memory, so the preview catches files we cannot change.
    if ! content="$(insert_tags "$text" "${missing[@]}")"; then
        echo "FAILED (no <tag> or closing tag found): $nfo" >&2
        (( ++failed ))
        continue
    fi

    list="$(printf '%s, ' "${missing[@]}")"
    echo "$nfo"
    echo "    adding: ${list%, }"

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
list="$(printf '%s, ' "${tags[@]}")"
echo "Tags:   ${list%, }"
if (( write )); then
    echo "Files: $count, updated: $updated, already tagged: $unchanged, failed: $failed"
else
    echo "Files: $count, would update: $updated, already tagged: $unchanged, failed: $failed"
    echo "Preview only. Add --write to change the files."
fi
(( failed == 0 ))
