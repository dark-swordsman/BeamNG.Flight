#!/usr/bin/env bash
# A local BeamMP server in a rootless Podman container (#146; development only, docs/TESTING.md "BeamMP server").
#
#   dev/beammp.sh build      build the image (dev/beammp/Containerfile; VERSION=v3.9.3 to pick a release)
#   dev/beammp.sh start      start it in the background (builds the image first if missing)
#   dev/beammp.sh console    attach to the server console (detach: Ctrl+P, Ctrl+Q; Ctrl+C stops the server)
#   dev/beammp.sh logs       print its output so far (-f to follow)
#   dev/beammp.sh stop       stop and remove the container (the data folder stays)
#   dev/beammp.sh dir        print the data folder
#
# Data folder (ServerConfig.toml, Resources/Server for plugins, Resources/Client for mod zips, logs):
# $XDG_STATE_HOME/beamng-flight-dev/beammp, outside the repo. Port 30814 TCP + UDP, on 127.0.0.1 only. The test plugin
# dev/beammp/plugins/BeamNGFlightTest is mounted read-only into Resources/Server (edits reload it live).
set -euo pipefail

# Podman: on PATH, else the static bundle in ~/.local/opt/podman (dark's setup: no system package; CLAUDE.local.md).
podman=$(command -v podman || echo "$HOME/.local/opt/podman/bin/podman")
podman() { "$podman" "$@"; }

image=localhost/beamng-flight-beammp
name=beamng-flight-beammp
here=$(cd "$(dirname "$0")" && pwd)
data=${XDG_STATE_HOME:-$HOME/.local/state}/beamng-flight-dev/beammp

build() { podman build --build-arg "VERSION=${VERSION:-v3.9.3}" -t "$image" "$here/beammp"; }

case ${1:-} in
  build) build ;;
  start)
    podman image exists "$image" || build
    mkdir -p "$data"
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
  *) sed -n '2,13p' "$0"; exit 1 ;;
esac
