# BeamNG.Earth API wish list

What we'd want added to or changed in BeamNG.Earth (its modding API, `beamngEarth_api`, or its behaviour), kept here
instead of filed upstream one by one (dark, 2026-12-06), so we don't clutter their repository with requests only we
need. One file per wish; this page says how the list works and indexes it by theme.

## When BeamNG.Earth lacks something

When BeamNG.Earth lacks something, does it in a way that doesn't suit flying, or does something unwanted, pick a route
and note it on the issue (label `beamng-earth`):

1. Do it ourselves: hook an internal, work around, build on the game's systems or other sources. A stopgap: hooks
   break.
2. A PR upstream (TecnaGamer/BeamNG.Earth), never by editing its files here.
3. Ask them to expose something they have in the API.
4. Ask for a new feature.

The world (terrain, weather, traffic, airport data) is theirs → 2-4, with 1 meanwhile; flying and avionics are ours.
3 and 4 aren't filed one by one: add the wish (or a tally line) here, as below; dark decides when to file.

## How this list works

- **Add a wish** (a new file, from the template below) whenever we hook one of BeamNG.Earth's internals or work
  around something its API lacks (route 1 above): the call we'd want (name, arguments, what it returns), what
  we do meanwhile and where. Add it to the index.
- **Tally** each time we run into it again: a dated line in the wish's file with the issue and what we needed, and the
  count in the index. Also list other people's requests on their repository that the same call would serve.
- **Escalate** to an issue on TecnaGamer/BeamNG.Earth (dark decides when) when:
  - a hook breaks (their internals changed under us): that wish goes up at once;
  - a wish keeps coming back (several tallies, or others asking for the same);
  - and then ask for the whole theme in one go, not one call: a broader, comprehensive API change done in one shot
    is more useful to them and to other add-ons than single calls.
- Frame a request as what add-ons in general would get from it, with BeamNG.Flight as one example user.
- When a wish is filed, link the upstream issue in its file and set its state; when it ships, move our code to it
  and delete the file.

## Index

| wish | theme | kind | tally | state |
|---|---|---|---|---|
| [Map tiles](map-tiles.md) | map | API | 1 | hooked (`tiles.lua`) |
| [Imagery credits with short names](imagery-credits.md) | map | API | 1 | hooked (`tiles.lua`) |
| [Ground heights over an area](ground-grid.md) | ground | API | 1 | worked around (`terrain.lua`) |
| [Live air traffic](air-traffic.md) | traffic | API | 2 | planned hook (#34, #150) |
| [Smooth weather and wind](weather-smoothing.md) | weather | behaviour | 1 | noted (#44) |
| [Cloud cover and cloud base in the weather](cloud-base.md) | weather | API | 1 | noted (#59) |
| [Weather at a place, not only at the player](weather-at-place.md) | weather | API | 1 | worked around (companion, #107) |
| [One repository for a mod and its companion](addon-mod-and-companion.md) | add-ons | behaviour | 1 | filed upstream (their #1679) |
| [Rebase hitch on fast jets](rebase-hitch.md) | world | behaviour | 1 | noted (#43) |
| [Velocities without the rebase's move](pose-velocity-rebase.md) | world | API | 1 | worked around (#117) |
| [Town texture load errors flooding the log](town-texture-errors.md) | world | behaviour | 1 | noted |
| [Open a web page for an add-on](open-page.md) | world | API | 1 | noted |
| [Core limit overridden by boosts](core-limit.md) | performance | behaviour | 1 | filed upstream (their #1643) |

## Template

```markdown
# <wish>

Theme: <map / ground / traffic / weather / world / ...>. Kind: API / behaviour. State: <hooked / worked around /
noted / filed (link) / shipped>.

**Wanted:** the call (name, arguments, what it returns), or the change, and why add-ons in general would use it.

**Meanwhile:** what we do instead, and where (file, function; the internal we hook, if any).

**Tally:**
- YYYY-MM-DD, #issue: what we needed it for.

**Others asking:** their issues the same thing would serve.
```
