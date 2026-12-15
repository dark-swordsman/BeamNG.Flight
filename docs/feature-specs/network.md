# Flight network (#151)

Players fly together through a **Flight server**: a small relay we publish and never host (radio spec Decided 5,
dark 2026-12-15). Whoever runs a BeamNG.Earth or BeamMP server can run one beside it, or anyone for their friends.
Game Lua can't reach the network, so each player's companion carries the traffic. First slice: the radio's control
data (#154); voice next. Goals and measures: #152.

Status: first slice built 2026-12-15 (#154): two players on a LAN server see each other's COM frequencies and
positions, and hear (as a carrier, no voice yet) who transmits within line of sight.

## How it fits

```
game Lua (net.lua) --TCP 127.0.0.1, JSON lines--> companion (network.py) --UDP, JSON datagrams--> Flight server
       ^  radio.lua: players transmitting = stations                                               | relays each
       +------------------------------------- the other players' states <--------------------------+ state to all
```

- **Flight server** (`server/`, a Go module: `relay.go` the relay, `main.go` flags and socket): Go, standard library
  only, one static binary; UDP port 51940 by default. Keeps only who's connected; knows nothing of the game (a state
  is opaque to it, passed on byte for byte). Not a game folder, so never in the mod zip.
- **Companion** (`companion/flightcompanion/network.py`): sends the game's state to the server as it comes, passes
  the server's messages to the game, tells the game how the link is.
- **Game** (`lua/ge/extensions/beamngFlight/net.lua`): settings `netServer` (address; empty = off) and `netName`
  (what others see; no accounts yet); our state whole every second and soon after the radio's part changes; the
  other players' latest states, dropped after 10 s unheard. A part of its own in core, `inactive` with a reason
  when off, without the companion or without an answer; `error` when refused.
- **Radio** (`radio.lua`): push to talk (key action "Push to talk (COM)", unbound by default) transmits on the mic's
  COM, which then hears nothing (as a real radio). A transmitting player is a station on their frequency at their
  place, antenna at their height above ground; reach is the radio horizon between the two (1.23 x (sqrt(h1) +
  sqrt(h2)) NM, heights in ft), no service volume. Reception runs at 4 Hz, so who's transmitting shows up to
  ~0.25 s after the state arrives (LATER: at once on a change, when voice needs it).

## Decided

1. **Our own server, run by anyone; we host nothing** (dark, 2026-12-15). Published with the code (`server/`), its
   own repository once it has users of its own.
2. **UDP, whole states**: a lost datagram costs nothing; the next one makes up for it. Datagrams under 1200 bytes.
3. **Relay to everyone** (dark, 2026-12-15): each client knows the whole roster (traffic, ATC later). A nearby
   filter when servers grow.
4. **Reception decided in each game** from lat / lon / altitude (dark, 2026-12-15: line of sight), so players need
   no shared world or anchors.
5. **Names as players set them**; accounts and abuse handling later (dark: features first). Option then: verify
   through an account players already have (BeamNG's, BeamMP's).
6. **Go** (dark, 2026-12-15, #156; the first slice was Python): Go's networking and ecosystem as the server grows
   (voice routing, later accounts), and one static binary per platform for hosts. Standard library only to start.

## The protocol (version 1)

JSON, `t` the type. Unknown types and fields are ignored (a newer side can add some); breaking changes bump `proto`.

Game -> companion (its line protocol, `companion.md`):
- `{"t": "netServer", "addr": "host[:port]"}` the server to use; `""` none. Sent on connecting and on a change.
- `{"t": "netState", "name": "..", "s": {state}}` our state, every second and soon after a change.

Companion -> game:
- `{"t": "netStatus", "state": "ok" | "inactive" | "error", "reason", "id", "players", "version"}` on a change.
- `{"t": "netPeer", "id", "name", "s"}` another player's state; `{"t": "netGone", "id"}` one left (`"all"`: the
  server went quiet).

Companion <-> server (UDP):
- -> `{"t": "state", "proto": 1, "name", "s"}`; the first one joins. -> `{"t": "bye"}` on leaving or changing server.
- <- `{"t": "here", "id", "players", "proto", "version"}` answering each state (no answer for 5 s: inactive).
- <- `{"t": "state", "id", "name", "s"}` another player's; `{"t": "gone", "id"}`; `{"t": "refused", "reason"}`
  (another protocol, server full).

A state `s` (all optional): `com` [kHz of each COM's active frequency], `tx` kHz transmitted on (absent when not),
`lat`, `lon` (deg), `alt` (m MSL), `agl` (m above ground).

## Load (#158)

`server/cmd/loadtest` plays N headless players against a server (how to run: `docs/TESTING.md`). Results
(2026-12-15): server and load test on one 16-thread desktop over loopback, 1 state a second each (~196 B):

| players | to server | from server, total (per player) | datagrams out/s | loss | delay median / p99 | server CPU, memory |
|---|---|---|---|---|---|---|
| 10 | 1.9 kB/s | 18 kB/s (1.8 kB/s) | 99 | 0 | 0.2 / 0.3 ms | ~0%, 10 MB |
| 100 | 20 kB/s | 1.9 MB/s (19 kB/s) | 10,000 | 0 | 0.4 / 1.6 ms | 4%, 10 MB |
| 300 | 59 kB/s | 18 MB/s (59 kB/s) | 90,000 | 0 | 1.4 / 4.5 ms | 33%, 14 MB |
| 400 | 79 kB/s | 30 MB/s (76 kB/s) | 157,000 | 7.7% | 392 / 685 ms | 112% (saturated), 13 MB |
| 1,000 | 199 kB/s | 33 MB/s (33 kB/s) | 181,000 | 83% | 969 / 1,752 ms | 118% (saturated), 15 MB |

- Traffic out grows with players squared (Decided 3): N x (N-1) datagrams a second. The relay's one goroutine
  tops out near 150,000-180,000 datagrams a second here (one `sendto` each), so **about 350 players** at 1 Hz;
  past that its receive buffer overflows, states are lost and late, and some players don't get their answers.
- Memory is no concern (14 MB at 1,000). Bandwidth is the other limit for a home host: 100 players already need
  ~2 MB/s (16 Mbit/s) up; 300, ~150 Mbit/s.
- What would raise it, when a server needs it: the nearby filter (send each player only those in radio range:
  traffic grows with N x neighbours, not N squared), batched sends (`sendmmsg`), or more than one sender.
  Voice (#155) adds its own load: measure it here when it exists.

## Findings

- (2026-12-15, #154) A level load stalls the game past the server's 10 s timeout: the player is dropped and joins
  again with a new id once the game runs (seen on both test machines). Harmless; others see them leave and return.
- (2026-12-15, #154) LAN test, server on a third machine: states arrived within a second both ways; reception by
  line of sight matched the formula (54 NM apart: nothing on the ground, the edge at 2,600 m, full at 4,000 m;
  1 NM apart on the ground: full).
- (2026-12-15, #156) The Go server, same LAN test: two games joined and saw each other's COM within a second; push
  to talk heard at full signal ~0.4 NM apart, nothing after release; a teleport kept the link. A headless player
  (the companion's network service with a fake link) works as a second player too (load tests: #158).
