# Firebird 5.0.4 + the corr-nonreserved patch (branch corr-nonreserved),
# built inside the official runtime image.
#
# The base image is pinned by digest: the build is reproducible, and the
# pin documents which base the engine replacement was validated against.
# Bumping the pin is a PR on its own (see README, "Base image").
ARG FB_BASE=firebirdsql/firebird:5@sha256:24acfdbddafd361b623bc8e039929ca489eaa7f09d5a631b4ec02c91f046999c

FROM ${FB_BASE} AS build
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends \
      build-essential autoconf automake libtool libtool-bin pkg-config cmake \
      libicu-dev zlib1g-dev libtomcrypt-dev libtommath-dev libtinfo-dev libedit-dev \
      binutils unzip zip python3 file chrpath ca-certificates \
 && rm -rf /var/lib/apt/lists/*
# The build context is the repository tree itself (see .dockerignore): src/
# already carries the corr-nonreserved patch and the -corrfix version
# marker, so whatever the branch builds is exactly what the image ships -
# there is no second source of truth to drift.
COPY . /src
# A native configure defaults to FB_TARGETS="Debug Release"; the image needs
# exactly one target. Generate the build system without configuring, pin
# FB_TARGETS to Release, then run configure - so no Debug target is built.
# The engine binaries are stripped in this stage (before the final COPY) so
# the runtime image carries no debug sections; stripping in the runtime
# stage would only add a layer and not shrink the image.
RUN cd /src \
 && NOCONFIGURE=1 ./autogen.sh \
 && sed -i 's/^FB_TARGETS="Debug Release"$/FB_TARGETS="Release"/' configure \
 && grep -q '^FB_TARGETS="Release"$' configure \
 && ./configure --enable-binreloc --prefix=/opt/firebird \
 && make -j"$(nproc)" \
 && { find gen/Release/firebird/bin gen/Release/firebird/lib gen/Release/firebird/plugins -type f -exec strip --strip-debug {} + 2>/dev/null || true; }

# The runtime stage replaces only the engine. No USER directive and no
# --chown: the base image runs as root (Config.User is empty) and keeps
# /opt/firebird root-owned, and the image must preserve that contract so
# operators that manage PVC ownership for the vanilla image work unchanged.
FROM ${FB_BASE}
COPY --from=build /src/gen/Release/firebird/bin/         /opt/firebird/bin/
COPY --from=build /src/gen/Release/firebird/lib/         /opt/firebird/lib/
COPY --from=build /src/gen/Release/firebird/intl/        /opt/firebird/intl/
COPY --from=build /src/gen/Release/firebird/plugins/     /opt/firebird/plugins/
COPY --from=build /src/gen/Release/firebird/firebird.msg /opt/firebird/firebird.msg
# The base image ships /tmp/firebird already populated with lock, monitor
# and snapshot files left over from its build-time initialization. A fresh
# container then starts a different engine instance, and the first connect
# to security5.fdb fails with "Database already opened with engine
# instance, incompatible with current". Drop the stale state so the first
# start is clean; the server recreates the directory on demand.
RUN rm -rf /tmp/firebird
# OCI provenance: which commit of this repository the image was built from,
# and which base image it swaps the engine into. CI fills the revision and
# created arguments; the base digest is the pinned one above.
ARG OCI_SOURCE=https://github.com/nikitos/firebird-corrfix
ARG OCI_REVISION=
ARG OCI_CREATED=
LABEL org.opencontainers.image.source="${OCI_SOURCE}" \
      org.opencontainers.image.revision="${OCI_REVISION}" \
      org.opencontainers.image.created="${OCI_CREATED}" \
      org.opencontainers.image.base.name="docker.io/firebirdsql/firebird:5" \
      org.opencontainers.image.base.digest="sha256:24acfdbddafd361b623bc8e039929ca489eaa7f09d5a631b4ec02c91f046999c" \
      org.opencontainers.image.version="5.0.4-corrfix"
# 5.0.4 stays a plain semver (monitoring parses it); the corrfix flavor is
# carried by FB_PATCH and by the -corrfix marker in the version string.
ENV FIREBIRD_VERSION=5.0.4 \
    FB_PATCH="corr-nonreserved: CORR added to non_reserved_word in src/dsql/parse.y; -corrfix marker in the version string (src/jrd/license.h)"
ENTRYPOINT ["tini", "--", "entrypoint.sh"]
CMD ["firebird"]
