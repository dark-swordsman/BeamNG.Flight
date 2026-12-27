# Data and network

What BeamNG.Flight sends and receives, and to where. In short: the mod itself never goes on the internet. Only the
optional companion program does: to fetch real weather reports, for which it sends just the area around the plane, and,
only if you join a Flight server, to send that server your name, position, radio and voice.

## The mod in the game

- **No internet connections.** The game's Lua can't make any, and the mod doesn't try.
- **BeamNG.Earth's data.** The map, imagery, terrain heights and the weather the world shows come from BeamNG.Earth,
  which downloads them itself under its own terms. BeamNG.Flight only reads what BeamNG.Earth already has, through its
  modding interface. See BeamNG.Earth's own documentation for what it fetches.
- **Install and updates.** BeamNG.Earth's Add-ons page downloads BeamNG.Flight's releases from GitHub
  (github.com/dark-swordsman/BeamNG.Flight) when you install or update it.
- **Settings** stay on your computer, in BeamNG's user folder (`settings/beamngFlight/`). Flight plan files you save in its plans folder (Little Navmap's, for example) are read from there, never
  changed or sent anywhere.

## The companion program (optional)

A small program beside the game, installed and started from BeamNG.Earth's Add-ons page ("BeamNG.Flight companion").
It fetches what the game can't. Without it the mod works, minus those features.

| what | where | sent | received | how often |
|---|---|---|---|---|
| The link to the game | 127.0.0.1, port 51930 (this computer only, never the network) | the plane's latitude and longitude, every 5 s | weather reports | while both run |
| Flying with others (optional: only once you set a Flight server's address) | the Flight server you chose (anyone can run one; BeamNG.Flight runs none), UDP port 51940 unless its address says another | the name you set, your COM radios' frequencies, the one you transmit on, your plane's latitude, longitude, altitude and height above ground, every second | the same from every other player on that server | while connected |
| Your voice (part of flying with others) | the same Flight server | the sound of your microphone, opened only while you hold push to talk, about 8 KB a second; the frequency you talk on | the voice of other players talking on a frequency your radios are tuned to | while you hold push to talk / while they talk |
| Real weather reports (METARs) for the radio's ATIS | aviationweather.gov (the US National Weather Service's Aviation Weather Center) | a box of latitude / longitude around the plane (about 90 NM each way) | the reports of the weather stations in it | every 5 minutes, and after a long move or a teleport |

The requests to aviationweather.gov carry no account, name or key: only the area and the program's name and version
(its "user agent", as the site asks). Like any web request, the site sees your IP address. To stop it: Stop the
companion on the Add-ons page (and untick "Starts with BeamNG.Earth"), or remove it.

## Flying with others

Only when you join a Flight server (the MFD's **SYS** page, **NETWORK**; off by default). A Flight server is a
small program that anyone can run ([Hosting a Flight server](hosting.md)), the BeamNG.Flight project runs none. It
passes what you send to every other player connected to it and keeps nothing but who's connected; whoever runs it sees
your IP address and what you send. There are no accounts yet: your name is what you set. To stop: press **LEAVE**
there.

Your voice: the companion opens your computer's default microphone only while you hold push to talk (key action
"Push to talk (COM)"), and closes it when you let go. What it hears then goes to the Flight server, which passes it
only to the players whose radios are tuned to the frequency you talk on; whether they hear it, and how clearly, is
worked out in their game from the distance between you. Nothing is recorded or kept, by the companion or the server.

