# Builds the BeamMP launcher for native Linux (#146; development only). BeamMP ships no Linux launcher binary: its
# docs have players build it with vcpkg and CMake. This builds it in a container, so the build tools stay out of the
# host; dev/beammp.sh launcher copies the result out (docs/TESTING.md "BeamMP server").
FROM docker.io/library/debian:13 AS build
RUN apt-get update && apt-get install -y --no-install-recommends build-essential cmake ninja-build git curl ca-certificates \
      zip unzip tar pkg-config perl linux-libc-dev && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 https://github.com/microsoft/vcpkg /vcpkg && /vcpkg/bootstrap-vcpkg.sh -disableMetrics
ARG VERSION=v2.8.1
RUN git clone --depth 1 -b ${VERSION} https://github.com/BeamMP/BeamMP-Launcher /src
WORKDIR /src
# Release: BeamMP's docs say a debug build can connect to a server only once.
RUN cmake -S . -B bin -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_TOOLCHAIN_FILE=/vcpkg/scripts/buildsystems/vcpkg.cmake \
      -DVCPKG_TARGET_TRIPLET=x64-linux && cmake --build bin --parallel

FROM scratch
COPY --from=build /src/bin/BeamMP-Launcher /BeamMP-Launcher
