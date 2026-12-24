# AGENTS.md

Bash scripts that create and update Jellyfin `.nfo` metadata files for a
library of rope/shibari tutorial videos. Run from inside a video folder;
they work recursively on everything below it.

| Script        | What it does                                                         |
|---------------|----------------------------------------------------------------------|
| `make-nfo.sh` | Creates `video.nfo` next to each video (title, actors, tags, ...).   |
| `tag-nfo.sh`  | Adds tags to every existing `.nfo` file (no duplicates).             |
| `fix-sorttitle.sh` | Sets `<sorttitle>` to the `<title>` in existing `.nfo` files.       |
| `find-missing.sh` | Lists files in the old `tv/shibari-study` missing from `videos/shibari`. |

Run either with `--help` for the options. The user commits to git
themselves; do not commit.

## Where the files live

- **Server (the real library):**
  `/run/user/1000/gvfs/ftp:host=100.112.72.63/data/media/videos/shibari`.
  This is an FTP share mounted by GNOME Files (gvfs), not a normal disk.
- **Local test copy:** `/home/nicolai/Videos/Love/Shibari-Study`. Same
  layout, fewer files. The user tests here before running on the server.
- Both have one folder per actor (`shibari/Gorgone/...`), optionally with
  season folders inside (`Gorgone/s21-Suspensions/e01-....mp4`).

## The server is slow: list once

Every file operation on the gvfs FTP mount is a network round trip. One
folder listing can take ~6 s, a full preview of ~180 videos took 2.5 min
while the user was copying files to the server, and a request can hang
indefinitely (the process sits in `request_wait_answer`). So the scripts:

- Run **one** `find` over the tree, and also collect the existing `.nfo`
  files in that same pass. "Does `video.nfo` exist?" is then an
  associative-array lookup (`have_nfo`), never a `-e`/`stat` per file.
- Never call `realpath` per file. `make-nfo.sh` resolves the root once
  (`pwd -P`) and builds full paths by string concatenation.
- Build each `.nfo` in memory and write it with a single `printf > file`,
  so a failure can't leave a half-written file.
- Writing with plain shell redirection works on the mount, including
  overwriting an existing file (tested). No `gio copy` needed.

If a run on the server hangs with no output, stop it and run it again.
That is safe because the scripts only write with `--write`.

## Behaviour decisions

- **Preview by default.** Nothing is written without `--write`.
  `make-nfo.sh` skips existing `.nfo` files unless `--force` is given.
- **Actor** = the folder directly inside the first folder whose name
  starts with `shibari` (any case: matches `shibari/` and
  `Shibari-Study/`), so it works from any subfolder. Otherwise it's the
  first folder below the starting folder.
  - `"A and B"` / `"A & B"` / `"A, B"` gives several actors.
  - The folder `Unknown` gives none.
  - `--actor` overrides it for every file.
- **Studio** only comes from `--studio NAME`; there is no default.
- **Tags**, in this order, kebab-case, duplicates dropped:
  1. the studio (`Shibari Study` -> `shibari-study`)
  2. the `--tags` list
  3. the video's actors
  4. the season folder, when the folder the file is directly in matches
     `s[0-9]{2}-*` (`s21-Suspensions` -> `s21-suspensions`)

  There is no default tag.
- **Title** cleanup from the filename, in order:
  1. drop the ` - shibari-study` suffix (`SITE_SUFFIX`)
  2. drop video ids: `[ce7YnNFc_AA]`, `[236955731]`, `_FhDmrpbQVPY_320x240`
  3. drop a trailing date or date+time, kept as `<premiered>`/`<year>`
  4. drop a trailing ` - Actor` when it matches the actor folder (word
     match, so `Kinoko` matches `Hajime Kinoko`)
  5. episode files: `e03-Nerve-Anatomy` / `e03 Nerve-Anatomy` ->
     `Nerve Anatomy` (hyphens become spaces, `-|-` becomes ` | `), and
     `10. Chokushin` -> `Chokushin`
- **`<sorttitle>`** is always the same as `<title>`, so duplicate videos
  sort next to each other. (It used to be `Less Is More 001 Leg Hug` for
  episodes, which hid duplicates; `fix-sorttitle.sh` repairs those files.)
- Filenames on the server change (the user renames files to fix them), so
  re-check real names before assuming a pattern.

## Jellyfin `.nfo` format

- Root element `<movie>`. The file is named like the video (`video.nfo`
  next to `video.mkv`), which Jellyfin picks up on a library scan or
  metadata refresh.
- Actors **must** be `<actor><name>X</name><type>Actor</type></actor>`.
  Jellyfin ignores a bare `<actor>X</actor>`.
- One `<tag>` element per tag. Leave out empty elements (no empty
  `<actor>`, `<studio>` or `<tag>`). `<plot></plot>` is always written.
- Escape `&`, `<` and `>` in text (the `xml` helper).

## Coding style

- Plain bash, `#!/usr/bin/env bash`, `set -u` (no `set -e`; failures are
  counted and reported instead).
- The header comment is the help text: `usage()` prints it with
  `sed -n '2,Ns/^# \{0,1\}//p'`. **When you add or remove header lines,
  update `N`** so `--help` shows the whole header.
- Options: `--flag VALUE` and `--flag=VALUE`, an optional single
  positional `FOLDER` (default `.`), unknown options are errors.
- Small one-line helpers (`trim`, `xml`, `kebab`, `dehyph`) built on
  `sed -E`; bash `[[ =~ ]]` with `BASH_REMATCH` for filename parsing.
- Sparse comments that explain why, with an example of the input
  (`"e03-Nerve-Anatomy"`).
- Console output per file: the `.nfo` path, then fields indented four
  spaces (`    title:  ...`, `    tags:   a, b`). Lists are shown
  comma+space separated. A summary with counts at the end, and a
  non-zero exit status when anything failed.
- The user's locale uses a decimal comma: never pass fractional numbers
  to bash `printf %f`.

## Testing

- Preview (no `--write`) on the local copy and on the server mount; both
  are read-only.
- Test writes on a scratch mirror: recreate the server's tree with empty
  files of the same names, then run with `--write`/`--force` there.
- Check the XML with `python3 -I -c 'import sys,xml.dom.minidom as m; m.parse(sys.argv[1])' FILE`
  (`xmllint` is not installed).
- Only write to the server or the local copy when the user asks.

## Known oddities in the current files

- `Fuoco/Positional Study Class - Fouco - ...` on the server: the typo
  keeps " - Fouco" in the title. The local copy has been fixed.
- `Hajime Kinoko/Kinoko_high.m4v` gives the title `Kinoko_high`, and the
  `KKD/` titles stay in Japanese.
- The 5 videos in `Gorgone/Suspension Techniques` already have `.nfo`
  files (server and local), so `make-nfo.sh` skips them unless `--force`.
