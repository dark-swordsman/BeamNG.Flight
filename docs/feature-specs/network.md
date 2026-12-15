# Flight network (#151)

Players fly together through a **Flight server**: a small relay we publish and never host (radio spec Decided 5,
dark 2026-12-15). Whoever runs a BeamNG.Earth or BeamMP server can run one beside it, or anyone for their friends.
Game Lua can't reach the network, so each player's companion carries the traffic. First slice: the radio's control
data (#154); then voice (#155). Goals and measures: #152.

Status: first slice built 2026-12-15 (#154): two players on a LAN server see each other's COM frequencies and
positions, and hear who transmits within line of sight. Voice built 2026-12-15 (#155): players talk on a frequency,
heard through the radio chain.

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

- **Voice** (#155): push to talk opens the companion's microphone (`mic.py`: ctypes, PulseAudio / PipeWire on Linux,
  winmm waveIn on Windows) and `voice.py` sends 20 ms mu-law frames straight to the server, never through the game.
  The server passes each frame to the players tuned to its frequency; their companion hands it to Lua (`netVoice`),
  Lua to the UI (`BeamNGFlightVoice`), and `radio/voice.js` plays it on the receiver that hears that talker (the
  radio's line of sight) through the radio chain. Below, "Voice".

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

7. **Voice from the companion's microphone** (dark, 2026-12-15): the game's UI can't open one (quirks/game-ui.md).
   ctypes into the system's sound library, no extra program; the capture in its own thread, sending to the server
   itself. Open only while push to talk is held (it opens in ~33 ms here).
8. **mu-law first** (dark, 2026-12-15): works everywhere with the standard library; Opus later (smaller, the UI can
   decode it; the companion needs an encoder on Windows: #159). Each frame names its codec.
9. **Routed by frequency** (dark, 2026-12-15): the server sends a frame only to players whose `com` holds its
   frequency. LATER (dark): by distance too, once the server keeps positions (the nearby filter).
10. **Mic automatic gain, which can be turned off** (dark, 2026-12-15): microphones differ widely (the first one
   tested gave 5% of full scale); settings `micAutoGain` (default on) and `micGainDb` by hand.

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
`lat`, `lon` (deg), `alt` (m MSL), `agl` (m above ground). The server reads `com` (voice routing); the rest is opaque.

Voice (an addition within protocol 1: an older side ignores what it can't parse):
- Game -> companion: `{"t": "voiceTx", "khz": f | absent, "autoGain", "gainDb"}` as push to talk starts / ends.
- Companion -> game: `{"t": "voiceStatus", "state": "ok" | "error", "reason"}` (the microphone);
  `{"t": "netVoice", "id", "khz", "seq", "codec", "d": base64}` another player's frame.
- Companion <-> server: one binary datagram a frame, big-endian: `'V'`, codec (1 = mu-law 8 kHz), sequence (u16),
  kHz (u32), talker id (u32; 0 from the talker, the server fills it in), then the sound (160 bytes for 20 ms).
  `server/voice.go`.

## Voice

- 50 frames a second while talking, 172 bytes each (8.6 kB/s, ~10 kB/s with UDP / IP headers) to the server, and the
  same to each listener on that frequency.
- The listener's UI: frames that come before the radio knows who hears that talker wait (up to 0.5 s); a frame also
  marks its talker as transmitting and has reception worked out at once (`radio.refresh`), so the first words
  aren't lost. Then a jitter buffer: a talk starts 80 ms late, frames placed by sequence (a lost one is 20 ms of
  silence, a late one starts the buffer over).
- Delay, mic to speaker, LAN (2026-12-15; the server on a third LAN machine, 0.1-0.3 ms round trips):

  | step | ms |
  |---|---|
  | mic: a 20 ms block + the sound server's buffer (PulseAudio's latency, logged at each release) | 20 + 35 |
  | companion -> server -> companion | < 1 |
  | companion -> Lua -> UI (one or two game frames) | ~15-30 |
  | UI: arrival to heard (measured: waiting for reception ~90, jitter buffer 80, audio out 64-80) | 190-250 |
  | **total** | **~0.3 s** |

  The biggest part is the wait for reception at the start of each talk, which the jitter buffer carries through
  the whole talk (#160). Over the internet: #148.

## Load (#158)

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
  Voice (#155) adds its own load: per talker 50 datagrams a second to each listener on the frequency (#161).

## Findings

- (2026-12-15, #155) Voice test, this PC: a headless talker (`dev/talker.py`) playing an ATIS recording and a
  recorded line reached the game's COM 1 whole (no frame lost or late), heard clearly through the radio chain
  (dark). LAN, server on a third machine: push to talk in the game opened the companion's microphone and a headless
  listener on the second machine got all 300 frames of a 6 s talk, arriving within 22 ms of a steady 20 ms; the
  other way, 300 frames to the game, none lost or late. The default mic on the test PC (a raw audio
  interface channel) gave peaks of 1.5-5% of full scale: hence the automatic gain.

- (2026-12-15, #154) A level load stalls the game past the server's 10 s timeout: the player is dropped and joins
  again with a new id once the game runs (seen on both test machines). Harmless; others see them leave and return.
- (2026-12-15, #154) LAN test, server on a third machine: states arrived within a second both ways; reception by
  line of sight matched the formula (54 NM apart: nothing on the ground, the edge at 2,600 m, full at 4,000 m;
  1 NM apart on the ground: full).
- (2026-12-15, #156) The Go server, same LAN test: two games joined and saw each other's COM within a second; push
  to talk heard at full signal ~0.4 NM apart, nothing after release; a teleport kept the link. A headless player
  (the companion's network service with a fake link) works as a second player too (load tests: #158).
