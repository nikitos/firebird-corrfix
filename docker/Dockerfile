ARG FB_BASE=firebirdsql/firebird:5
ARG FB_VERSION=v5.0.4

FROM ${FB_BASE} AS build
USER root
ARG FB_VERSION
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends \
      build-essential autoconf automake libtool libtool-bin pkg-config cmake \
      libicu-dev zlib1g-dev libtomcrypt-dev libtommath-dev libtinfo-dev libedit-dev \
      unzip zip python3 file chrpath git ca-certificates \
 && rm -rf /var/lib/apt/lists/*
RUN git -c core.autocrlf=false clone --depth 1 --branch ${FB_VERSION} https://github.com/FirebirdSQL/firebird.git /src
COPY patches/01-corr-nonreserved.patch /tmp/
# A native configure defaults to FB_TARGETS="Debug Release"; the image needs
# exactly one target. Generate the build system without configuring, pin
# FB_TARGETS to Release, then run configure - so no Debug target is built.
RUN cd /src && git apply -v /tmp/01-corr-nonreserved.patch \
 && NOCONFIGURE=1 ./autogen.sh \
 && sed -i 's/^FB_TARGETS="Debug Release"$/FB_TARGETS="Release"/' configure \
 && grep -q '^FB_TARGETS="Release"$' configure \
 && ./configure --enable-binreloc --prefix=/opt/firebird \
 && make -j"$(nproc)" && make dist

FROM ${FB_BASE}
USER root
# only the engine is replaced: configuration, security5.fdb and the entrypoint stay from the base image
COPY --from=build --chown=firebird:firebird /src/gen/Release/firebird/bin/         /opt/firebird/bin/
COPY --from=build --chown=firebird:firebird /src/gen/Release/firebird/lib/         /opt/firebird/lib/
COPY --from=build --chown=firebird:firebird /src/gen/Release/firebird/intl/        /opt/firebird/intl/
COPY --from=build --chown=firebird:firebird /src/gen/Release/firebird/plugins/     /opt/firebird/plugins/
COPY --from=build --chown=firebird:firebird /src/gen/Release/firebird/firebird.msg /opt/firebird/firebird.msg
# The base image ships /tmp/firebird already populated with lock, monitor
# and snapshot files left over from its build-time initialization. A fresh
# container then starts a different engine instance, and the first connect
# to security5.fdb fails with "Database already opened with engine
# instance, incompatible with current". Drop the stale state so the first
# start is clean; the server recreates the directory on demand.
RUN rm -rf /tmp/firebird
ENV FIREBIRD_VERSION=5.0.4-corrfix \
    FB_PATCH="corr-nonreserved: CORR added to non_reserved_word in src/dsql/parse.y"
USER firebird
ENTRYPOINT ["tini", "--", "entrypoint.sh"]
CMD ["firebird"]
