#!/usr/bin/env bash
# A local BeamMP server in a rootless Podman container (#146; development only, docs/TESTING.md "BeamMP server").
#
#   dev/beammp.sh build      build the image (dev/beammp/Containerfile; VERSION=v3.9.3 to pick a release)
#   dev/beammp.sh start      start it in the background (builds the image first if missing)
#   dev/beammp.sh console    attach to the server console (detach: Ctrl+P, Ctrl+Q; Ctrl+C stops the server)
#   dev/beammp.sh logs       print its output so far (-f to follow)
#   dev/beammp.sh stop       stop and remove the container (the data folder stays)
#   dev/beammp.sh dir        print the data folder
#   dev/beammp.sh launcher   build the BeamMP launcher for Linux (dev/beammp/launcher.Containerfile) into
#                            ~/.local/opt/beammp-launcher (LVERSION=v2.8.1 to pick a release)
#   dev/beammp.sh remote HOST install|update|start|stop|restart|status|logs
#                            the server as a systemd service on another Linux host over SSH (see the command)
#   dev/beammp.sh play [N]   start the launcher and the game on a separate user folder for multiplayer tests
#                            (N = 2: a second player on the same machine, joining as a guest)
#                            ($XDG_DATA_HOME/BeamNG/BeamNG.drive-mp; the first time, settings/ is copied from the normal
#                            user folder): joining a BeamMP server turns off every mod the server doesn't send, so this
#                            keeps the normal user folder's mods as they are. Join: Direct Connect, 127.0.0.1, 30814.
#
# Data folder (ServerConfig.toml, Resources/Server for plugins, Resources/Client for mod zips, logs):
# $XDG_STATE_HOME/beamng-flight-dev/beammp, outside the repo. Port 30814 TCP + UDP, on 127.0.0.1 only. The test plugin
# dev/beammp/plugins/BeamNGFlightTest is mounted read-only into Resources/Server (edits reload it live); the client
# test mod dev/beammp/client/bngfmptest is packed into Resources/Client at each start.
set -euo pipefail

# Podman: on PATH, else the static bundle in ~/.local/opt/podman (dark's setup: no system package; CLAUDE.local.md).
podman=$(command -v podman || echo "$HOME/.local/opt/podman/bin/podman")
podman() { "$podman" "$@"; }

image=localhost/beamng-flight-beammp
name=beamng-flight-beammp
here=$(cd "$(dirname "$0")" && pwd)
data=${XDG_STATE_HOME:-$HOME/.local/state}/beamng-flight-dev/beammp

# The client test mod (dev/beammp/client/bngfmptest), packed fresh into $1: the server sends it to players who join.
pack_testmod() {
  python3 -c 'import sys, zipfile, pathlib
src = pathlib.Path(sys.argv[1])
with zipfile.ZipFile(sys.argv[2], "w", zipfile.ZIP_DEFLATED) as z:
    for f in sorted(src.rglob("*")):
        if f.is_file(): z.write(f, f.relative_to(src).as_posix())' "$here/beammp/client/bngfmptest" "$1"
}

build() { podman build --build-arg "VERSION=${VERSION:-v3.9.3}" -t "$image" "$here/beammp"; }

case ${1:-} in
  build) build ;;
  start)
    podman image exists "$image" || build
    mkdir -p "$data/Resources/Client"
    pack_testmod "$data/Resources/Client/bngfmptest.zip"
    # --init: as the container's first process the server never got SIGTERM (podman stop waited, then killed it);
    # a small init in front passes it on and it stops at once.
    # keep-id: the server runs as dark's user, so the files it writes in the data folder are dark's.
    podman run -d -it --rm --init --name "$name" --userns=keep-id \
      -v "$data:/beammp:Z" -v "$here/beammp/plugins/BeamNGFlightTest:/beammp/Resources/Server/BeamNGFlightTest:ro" \
      -p 127.0.0.1:30814:30814/tcp -p 127.0.0.1:30814:30814/udp "$image"
    echo "started; data in $data" ;;
  console) podman attach "$name" ;;
  logs) shift; podman logs "$@" "$name" ;;
  stop) podman stop "$name" ;;
  dir) echo "$data" ;;
  launcher)
    out=$HOME/.local/opt/beammp-launcher
    mkdir -p "$out"
    podman build --build-arg "VERSION=${LVERSION:-v2.8.1}" -f "$here/beammp/launcher.Containerfile" \
      -o "type=local,dest=$out" "$here/beammp"
    echo "built: $out/BeamMP-Launcher" ;;
  play)
    # play [N]: player N (default 1). Each player has its own user folder (BeamNG.drive-mp, -mp2, ...), launcher
    # folder (its login and cache) and launcher ports (4444 + 10 * (N - 1), and the next one up), so two games on one
    # machine can join together. The server kicks an account already connected, so player 2 joins as a guest.
    n=${2:-1}
    bng=${XDG_DATA_HOME:-$HOME/.local/share}/BeamNG
    mp=$bng/BeamNG.drive-mp
    ((n == 1)) || mp=$mp$n
    port=$((4444 + 10 * (n - 1)))
    if [[ ! -d $mp/current/settings && -d $bng/BeamNG.drive/current/settings ]]; then
      mkdir -p "$mp/current" && cp -r "$bng/BeamNG.drive/current/settings" "$mp/current/"
    fi
    launcher=$HOME/.local/opt/beammp-launcher
    if ((n > 1)); then
      # Its own copy: the launcher keeps Launcher.cfg, its login key and its mod cache beside its program.
      dir=${XDG_STATE_HOME:-$HOME/.local/state}/beamng-flight-dev/beammp-launcher$n
      mkdir -p "$dir" && cp -u "$launcher/BeamMP-Launcher" "$dir/"
      launcher=$dir
      # BeamMP's mod reads the launcher's port from the game setting launcherPort (MPConfig.lua); a setting the game
      # has no default for is kept in the user folder's settings/settings.json.
      python3 -c 'import json, sys
p = sys.argv[1]
try: d = json.load(open(p))
except (OSError, ValueError): d = {}
d["launcherPort"] = int(sys.argv[2])
json.dump(d, open(p, "w"), indent=2)' "$mp/current/settings/settings.json" "$port"
    fi
    # On Linux the launcher ignores --user-path and always writes mods/multiplayer into the default user folder (its
    # GetGamePath reads the home folder only), so it and the game it starts run in a mount namespace (bubblewrap, no
    # root) where this player's folder is mounted over the default one; outside, the normal user folder stays
    # untouched. -userpath names the folder holding "current" (the game adds it).
    cd "$launcher"
    exec bwrap --dev-bind / / --bind "$mp" "$bng/BeamNG.drive" ./BeamMP-Launcher --port "$port" -- -userpath "$mp" ;;
  remote)
    # remote <ssh host> install | update | start | stop | restart | status | logs: the same server as a systemd
    # service on another Linux host (dev/beammp/beammp-server.service), reached over SSH as the user beammp, and as
    # root for installing and systemctl. install: the server binary (taken from our image), the service, the config
    # (copied from the local data folder the first time only: it holds the AuthKey) and update's files. update: the
    # test plugin and test mod, then a restart.
    host=${2:?remote needs an ssh host}
    unit=beammp-server
    root() { ssh -o BatchMode=yes -l root "$host" "$@"; }
    user() { ssh -o BatchMode=yes "$host" "$@"; }
    update() {
      local tmp; tmp=$(mktemp -d)
      pack_testmod "$tmp/bngfmptest.zip"
      user 'mkdir -p ~/server/Resources/Server/BeamNGFlightTest ~/server/Resources/Client'
      scp -q "$here/beammp/plugins/BeamNGFlightTest/main.lua" "$host:server/Resources/Server/BeamNGFlightTest/"
      scp -q "$tmp/bngfmptest.zip" "$host:server/Resources/Client/"
      rm -r "$tmp"
    }
    case ${3:-} in
      install)
        podman image exists "$image" || build
        tmp=$(mktemp -d)
        cid=$(podman create "$image") && podman cp "$cid:/usr/local/bin/beammp-server" "$tmp/BeamMP-Server"
        podman rm "$cid" >/dev/null
        root 'id beammp >/dev/null 2>&1 || useradd -m -s /bin/bash beammp'
        user 'mkdir -p ~/server && chmod 700 ~/server'
        scp -q "$tmp/BeamMP-Server" "$host:server/BeamMP-Server" && rm -r "$tmp"
        user 'test -f ~/server/ServerConfig.toml' || { scp -q "$data/ServerConfig.toml" "$host:server/" && user 'chmod 600 ~/server/ServerConfig.toml'; }
        update
        scp -q "$here/beammp/beammp-server.service" "root@$host:/etc/systemd/system/$unit.service"
        root "systemctl daemon-reload && systemctl enable $unit && systemctl restart $unit && systemctl is-active $unit" ;;
      update) update && root "systemctl restart $unit && systemctl is-active $unit" ;;
      start | stop | restart | status) root "systemctl $3 $unit" ;;
      logs) root "journalctl -u $unit -n ${4:-50} --no-pager -o cat" | sed -E 's/\x1b\[[0-9;]*[A-Za-z]//g' ;;
      *) echo "remote <ssh host> install | update | start | stop | restart | status | logs [lines]"; exit 1 ;;
    esac ;;
  *) sed -n '2,23p' "$0"; exit 1 ;;
esac
