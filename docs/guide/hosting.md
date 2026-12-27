# Hosting a Flight server

To fly with others, one of you runs a **Flight server**: a small program that passes each player's position, radio
and voice on to the others. The BeamNG.Flight project runs none, so a group needs one of its own. It doesn't need
the game: it can run on a player's computer, or on another one that stays on, for example beside a BeamNG.Earth or
BeamMP server. If someone else already hosts one, you don't need this chapter.

## Get it

Open the [releases](https://github.com/dark-swordsman/BeamNG.Flight/releases) and download the one file for the
computer that will run it (each release lists its files under "Assets"):

| Computer | File |
|---|---|
| Windows | `beamng-flight-server-windows-amd64.exe` |
| Linux | `beamng-flight-server-linux-amd64` |
| Mac with Apple silicon (M1 or newer) | `beamng-flight-server-macos-arm64` |
| Mac with an Intel processor | `beamng-flight-server-macos-amd64` |

There is nothing to install: the file is the whole program. The Windows (10 or newer) and Linux files are for the
usual 64-bit Intel and AMD processors; the Mac ones need macOS 13 or newer.

**Tested on Linux only.** The Windows file has not been tried on a real Windows computer. **The Mac files come with no
promise at all:** nobody here has a Mac, so they may not even start. If you try one, please [say how it went](https://github.com/dark-swordsman/BeamNG.Flight/discussions).

The files aren't signed, which costs a yearly fee, so Windows and macOS may warn that they don't know who made the
program. The steps below say how to run it anyway. Only do that with a file from the releases page above.

## Run it

### Windows

1. Double-click the file. If "Windows protected your PC" comes up, click **More info**, then **Run anyway**.
2. If the Windows firewall asks, allow access for the network you use (private for a home network).
3. A window opens and stays open while the server runs.

### Linux

In a terminal, in the folder with the file:

1. Allow it to run (once): `chmod +x beamng-flight-server-linux-amd64`
2. Start it: `./beamng-flight-server-linux-amd64`

### Mac

In Terminal, in the folder with the file (for an Intel Mac, `amd64` instead of `arm64`):

1. Allow it to run (once): `chmod +x beamng-flight-server-macos-arm64`
2. Start it: `./beamng-flight-server-macos-arm64`
3. If macOS blocks it, open System Settings, **Privacy & Security**, click **Open Anyway** near the bottom, and start
   it again.

### Is it running?

Its first line gives its version and port, for example
`I BeamNG.Flight server 0.3.0 (protocol 1) on UDP 0.0.0.0:51940, up to 64 players`. After that it writes a line when a
player joins or leaves. To stop it, press **Ctrl+C** in its window (on a Mac too), or close the window.

## Let the others reach it

The server uses one port: **UDP 51940**. UDP matters: opening the port for TCP does nothing.

- **On the server's computer**: if it has a firewall, allow UDP 51940 in.
- **On the same home network**: that's all. Give the others the computer's local address (often `192.168.` and two
  more numbers).
- **Over the internet**: in your router's settings, forward UDP port 51940 to the server's computer (usually called
  "port forwarding"), and give the others your public address. Some internet providers share one public address
  between customers, and then forwarding doesn't work: run the server on a rented one, or let someone else host.

If you changed the port, give it with the address, like `203.0.113.5:51950`.

There are no passwords or accounts: anyone who knows the address can join. Share it only with people you want there.
Whoever runs the server can see the players' names and IP addresses in its window; it saves nothing. What players send
is in [Data and network](data.md#flying-with-others).

## Options

Add these after the file's name in a terminal, for example `./beamng-flight-server-linux-amd64 -port 51950 -max 10`.
On Windows, open a terminal in the file's folder: `.\beamng-flight-server-windows-amd64.exe -port 51950`.

| Option | What it does | Without it |
|---|---|---|
| `-port` | the UDP port | 51940 |
| `-max` | the most players at once | 64 |
| `-host` | listen on only one of the computer's addresses | all of them (IPv4) |

A few friends need very little: ten players make about 20 KB a second of upload, plus about 10 KB a second to each
player listening while someone talks. It grows quickly with more players: a hundred need about 2 MB a second.
