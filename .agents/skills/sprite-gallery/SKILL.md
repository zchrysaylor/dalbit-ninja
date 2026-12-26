---
name: sprite-gallery
description: >-
  Publish, tag and look up art in the Dalbit Gallery, the hosted Executor app that mirrors every PNG
  under art/. Use after creating, editing, renaming or deleting any sprite, tile or UI sheet, and when
  the user asks to see, find, tag or link to sprites.
---

# Sprite Gallery

The user reviews art at https://dalbit-gallery.saylor.executor.website. The repo's `art/` folder is the
source of truth; the gallery is a copy that you push to.

## After any art change, push it

Finish the art first: PNG exported, `.aseprite` beside it, `./dev/check` passing. Then, without waiting to
be asked:

```bash
dev/gallery/push art/sprites/joseon     # files or folders you changed; no arguments pushes all of art/
```

Only new or changed sheets are sent, so repeating it is safe. The open page updates by itself. Give the
user a link to what changed: `?q=<words>`, `?origin=joseon|ninja|custom`, `?tags=<tag>,<tag>`,
`?game=yes|no` or `?sprite=<id>`, for example
`https://dalbit-gallery.saylor.executor.website/?q=joseon-weapons`.

After a rename or deletion, add `--prune` with the affected folder. It removes gallery sheets that this
checkout lacks, so first run it with `--dry-run`: another branch may have pushed art that you do not have.

## Then tag what is new

Tags let the user filter the gallery by what things are. They live only in the app: never write them into
this repo, including this file, art READMEs and slice data.

1. Call `tools["dalbit-gallery"].search` with `{"untagged": true}` for the sprites that need tags. Look at
   any you are unsure of with `view`.
2. Call `tools["dalbit-gallery"].tags` for the tags in use.
3. Call `tools["dalbit-gallery"].tag` once for all of them, with one to four tags each, saying what the thing
   is and what it is for:
   `{"changes": [{"id": "joseon-props/broom", "add": ["<tag>"]}]}`

Reuse existing tags. An unknown tag is refused unless you also list it in `newTags`; do that only when
nothing in use fits and other sprites could share the new one. Use one lowercase singular word where you
can. Do not tag origin, sheet, colour or whether the game uses it, because the gallery already knows. A
renamed file keeps its tags if you push it before pruning the old name. `renameTag` merges two tags that
mean the same.

## Names decide how art is filed

- `joseon-` for Joseon-era art, `ninja-` for Ninja Adventure pack art, no prefix for other custom art. Put
  the prefix on the file name even inside a `joseon/` folder.
- Name every piece of a sheet with an Aseprite slice. Each slice becomes its own gallery entry,
  `<file>/<slice>`; a sheet without slices appears as one image.

## "In the game" comes from GitHub

`art/loaded.txt` lists every art file the game opens at startup. `./dev/check` compares it with what LÖVE
really loads; if it is stale, the check rewrites it and fails once, so commit the new file and run again.
Never edit it by hand. The app reads it from the `main` branch every 30 minutes, so the gallery's Game
filter changes when a branch is merged, not when you push art. `tools["dalbit-gallery"].syncGame` refreshes
it at once.

## Look sprites up

With the Executor MCP, or `executor call '<tool>' --input '<json>'`:

- `tools["dalbit-gallery"].search` with `{"text": "joseon lantern"}` returns ids, files,
  pixel rectangles and tags. It also takes `tags`, `origin`, `inGame` and `untagged`.
- `tools["dalbit-gallery"].view` with `{"id": "joseon-weapons/hwando"}` returns the image.

## Change the app

Its source is `dev/gallery/app`. Migrations already deployed cannot be edited; add a new one.

```bash
executor apps deploy --app app_d6f7fa0e-bf79-49e5-8ca9-bda73079a5e8 --files dev/gallery/app
```

If `executor` reports that you are signed out, ask the user to run `executor login`.
