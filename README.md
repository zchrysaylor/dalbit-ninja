# Dalbit Ninja

*달빛 닌자*

> 달빛  /dal.bit/  n.  moonlight

A GBA-inspired top-down game built with LÖVE 11.5 (LuaJIT + Box2D).

## Running

```bash
love .                     # Run the game
./dev/check                # Format, lints, LuaLS typecheck, art check, and headless unit tests
love . --scenario combat   # Run a scripted playtest scenario (see dev/scenarios/)
```

## Docs site

The interactive field guide to the tilemap engine lives in [www/](www/). It is a static Astro site for Cloudflare Workers.

```bash
cd www
bun install
bun run dev                # Local server with live reload
bun run check              # Typecheck
bun run cf:dev             # Build, then serve through the Worker locally
bun run deploy             # Build and publish to Cloudflare
```

The labs draw tiles, routes and sort frames compiled by the real engine. After changing tile art or tilemap code, refresh them from the repo root:

```bash
love . --scenario - < www/scripts/export-labs.lua
```

The web fonts are subsets, including one of the game's Korean Calligraphy. If a font changes or a page needs a new symbol, install OpenMono Kinky and OpenMono Nerd, download [Dokdo](https://fonts.google.com/specimen/Dokdo) and rebuild from `www/`:

```bash
uvx --with brotli --from fonttools python scripts/build-fonts.py Dokdo-Regular.ttf
```

## Resources

- [Challacade](https://www.youtube.com/@Challacade)
- [GD50](https://youtube.com/playlist?list=PLhQjrBD2T383Vx9-4vJYFsJbvZ_D17Qzh&si=jj8o_NLrpyr_ezwn)

## Attribution

- UI art (`art/ui/paper/`, `art/ui/hologram/`): adapted & recolored to the Apollo palette from Complete UI Essential Pack by [Crusenho Agus Hennihuno](https://crusenho.itch.io) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)).
- Korean Calligraphy font (`fonts/korean-calligraphy/Korean_Calligraphy.ttf`): by hiJoju ([dafont](https://www.dafont.com/korean-calligraphy.font)). `dev/clean_korean_calligraphy.py` unmapped its undrawn characters so OpenMono Kinky can supply them.
