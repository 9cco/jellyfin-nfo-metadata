#!/usr/bin/env bash
# List files in an old folder that are missing from a new folder, recursively.
#
# Usage: find-missing.sh [--old FOLDER] [--new FOLDER]
#
#   --old  folder being copied from (default: the server's tv/shibari-study)
#   --new  folder being copied to   (default: the server's videos/shibari)
#
# A file counts as present when a file with the same name and the same size
# exists anywhere below the new folder; the folder layout may differ. Missing
# files are printed one per line, relative to the ".../data" folder. No output
# and exit status 0 means the new folder holds every file of the old one.
# A renamed or half-copied file is reported as missing.

set -u

usage() { sed -n '2,13s/^# \{0,1\}//p' "$0"; exit "${1:-0}"; }

server="/run/user/1000/gvfs/ftp:host=100.112.72.63/data/media"
old="$server/tv/shibari-study" new="$server/videos/shibari"
while (( $# )); do
    case "$1" in
        --old|--new) [[ $# -ge 2 ]] || { echo "$1 needs a value" >&2; exit 1; }
                     declare "${1#--}=$2"; shift ;;
        --old=*)     old="${1#*=}" ;;
        --new=*)     new="${1#*=}" ;;
        -h|--help)   usage ;;
        *)           echo "Unknown option: $1" >&2; exit 1 ;;
    esac
    shift
done

# Resolve each folder once; output paths are built from these by string
# concatenation, not per file.
old="$(cd -- "$old" 2>/dev/null && pwd -P)" || { echo "Folder not found: --old" >&2; exit 1; }
new="$(cd -- "$new" 2>/dev/null && pwd -P)" || { echo "Folder not found: --new" >&2; exit 1; }

# ".../data/media/tv/x" -> "media/tv/x"
rel() { [[ "$1" == */data/* ]] && printf '%s\n' "${1#*/data/}" || printf '%s\n' "$1"; }

tmp="$(mktemp -d)" || exit 1
trap 'rm -rf -- "$tmp"' EXIT

# One find per tree. A failed listing (unreadable folder, dropped connection)
# would make the result incomplete, so it aborts instead of looking clean.
echo "Listing $(rel "$new") ..." >&2
find "$new" -type f -printf '%s/%f\0' > "$tmp/new" || { echo "Listing the new folder failed; result would be incomplete" >&2; exit 2; }
echo "Listing $(rel "$old") ..." >&2
find "$old" -type f -printf '%s/%P\0' > "$tmp/old" || { echo "Listing the old folder failed; result would be incomplete" >&2; exit 2; }

# Keys are "size/name": "/" can't occur in a filename, so they're unambiguous.
declare -A have=()
n_new=0
while IFS= read -r -d '' k; do have["$k"]=1; (( ++n_new )); done < "$tmp/new"

checked=0 missing=0
while IFS= read -r -d '' e; do
    size="${e%%/*}" path="${e#*/}"
    (( ++checked ))
    [[ -n "${have["$size/${path##*/}"]+x}" ]] && continue
    rel "$old/$path"
    (( ++missing ))
done < <(sort -z "$tmp/old")

echo "Checked $checked files in $(rel "$old") against $n_new in $(rel "$new"): $missing missing" >&2
(( checked )) || echo "Warning: the old folder has no files at all" >&2
(( missing == 0 ))
