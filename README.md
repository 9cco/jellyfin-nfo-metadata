# jellyfin-nfo-metadata

Bash scripts that write Jellyfin metadata (`.nfo` files) for a folder of
videos, based on folder and file names. Both work recursively from the folder
you run them in, and only **preview** what they would do until you add `--write`.

- `make-nfo.sh` creates a `video.nfo` next to every video.
- `tag-nfo.sh` adds tags to `.nfo` files that already exist.
- `fix-sorttitle.sh` sets the sort title to the title in existing `.nfo` files.

## Folder layout

The actor is taken from the folder directly inside the `shibari` folder
(or any folder whose name starts with "shibari", e.g. `Shibari-Study`):

```
shibari/
  Gorgone/                          actor "Gorgone"
    Cocoon | Harness - Gorgone.mkv
    s21-Suspensions/                season folder, added as tag "s21-suspensions"
      e01-Intro.mp4
  Lief Bound and Icarus/            two actors
  Unknown/                          no actor
```

Titles are cleaned up from the filename: video ids, dates, a trailing
` - Actor` and episode prefixes such as `e01-` or `10. ` are removed.

## Create .nfo files

```
cd /path/to/shibari
/path/to/make-nfo.sh --studio "Shibari Study" --tags "tutorial,rope safety"          # preview
/path/to/make-nfo.sh --studio "Shibari Study" --tags "tutorial,rope safety" --write  # create
```

| Option          | Meaning                                                        |
|-----------------|----------------------------------------------------------------|
| `FOLDER`        | folder to work on (default: the current folder)                |
| `--tags "a,b"`  | tags for every video                                           |
| `--studio NAME` | studio for every video, also added as a tag                    |
| `--actor NAME`  | use this actor instead of the folder name                      |
| `--write`       | create the files                                               |
| `--force`       | overwrite `.nfo` files that already exist (otherwise skipped)  |

Each video is tagged with the studio, the `--tags`, its actors and its
season folder. All tags are made kebab-case (`Rope Safety` -> `rope-safety`).

## Add tags later

```
/path/to/tag-nfo.sh --tags "beginner"          # preview
/path/to/tag-nfo.sh --tags "beginner" --write  # add the tags
```

Tags a file already has are left alone, so it is safe to run more than once.

## Fix sort titles

```
/path/to/fix-sorttitle.sh          # preview
/path/to/fix-sorttitle.sh --write  # set <sorttitle> to <title>
```

## Afterwards

In Jellyfin, scan the library or refresh its metadata so the new `.nfo`
files are read.

Run any script with `--help` for the full details.
