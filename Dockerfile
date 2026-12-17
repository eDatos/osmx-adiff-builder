# EDATOS-5784: adiff-builder image
# Builds/installs the THREE binaries of the augmented-diff pipeline WITHOUT modifying their code:
#   - osmx     (C++, bdon/OSMExpress)   -> expand/query/update of the OSMExpress store (.osmx)
#   - osmx-rs  (Rust, jake-low/osmx-rs) -> augmented-diff --split  (crate published as "osmx")
#   - osm      (Rust, jake-low/osm-cli) -> osm replication <url>   (lists replication files)
# Plus: make, python3, xmlstarlet, curl (for the osmx-adiff-builder blueprint scripts).

############################ Stage 1: osmx (C++) ############################
FROM debian:bookworm AS osmx-cpp
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    git ca-certificates cmake clang make \
    libbz2-dev zlib1g-dev libexpat1-dev libssl-dev python3-dev \
 && rm -rf /var/lib/apt/lists/*
# EDATOS-5784: no upstream pin (OSMExpress is not in Annex A); clones main. The .osmx is ALWAYS written by
# osmx (C++); osmx-rs only reads it (augmented-diff), minimizing LMDB compatibility risks.
# EDATOS-5941: pinned so that two CI builds of the same commit produce the same binary.
ARG OSMEXPRESS_COMMIT=045a515132e91a3679ce3df27329937c9b8b221a
RUN git clone --recursive https://github.com/bdon/OSMExpress.git /src \
 && git -C /src checkout "$OSMEXPRESS_COMMIT" && git -C /src submodule update --init --recursive
WORKDIR /src
RUN cmake -DCMAKE_BUILD_TYPE=Release . && make -j"$(nproc)" osmx
# EDATOS-5784: binary at /src/osmx

############################ Stage 2: Rust tools ############################
FROM rust:bookworm AS rust-tools
ENV DEBIAN_FRONTEND=noninteractive
# EDATOS-5784: capnproto codegen for osmx-rs (lib osmx); libxml2-dev/pkg-config/libclang: the osmx-rs binary
# depends on the `libxml` crate (libxml2 bindings, via bindgen).
RUN apt-get update && apt-get install -y --no-install-recommends \
    capnproto pkg-config libxml2-dev clang libclang-dev \
 && rm -rf /var/lib/apt/lists/*
# EDATOS-5784: osmx-rs — the published "osmx" crate is library-ONLY (it has no binary). The CLI binary lives in the
# "bin" workspace member (package osmx-rs) -> it must be installed from git.
RUN cargo install --git https://github.com/jake-low/osmx-rs --tag v0.3.0 osmx-rs
# EDATOS-5784: osm-cli published binary crate (produces the "osm" binary)
RUN cargo install osm-cli
# EDATOS-5784: binaries at /usr/local/cargo/bin: osmx-rs, osm

############################ Stage 3: runtime ##############################
FROM debian:bookworm-slim
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash make python3 xmlstarlet curl ca-certificates gzip util-linux \
    libssl3 libexpat1 libbz2-1.0 zlib1g libstdc++6 libxml2 \
 && rm -rf /var/lib/apt/lists/*
COPY --from=osmx-cpp /src/osmx                     /usr/local/bin/osmx
COPY --from=rust-tools /usr/local/cargo/bin/osmx-rs /usr/local/bin/osmx-rs
COPY --from=rust-tools /usr/local/cargo/bin/osm     /usr/local/bin/osm
COPY merge_adiffs.py /usr/local/bin/merge_adiffs.py
# EDATOS-5941: gc.sh too, run hourly by run.sh (retention of stage-data/split-adiffs).
COPY update.sh run.sh merge.mk gc.sh /opt/adiff/
# EDATOS-5806: normalise line endings — the build context may carry CRLF (e.g. git core.autocrlf=true on Windows),
# which breaks these scripts inside the Linux image ("$'\r': command not found" / syntax errors).
RUN sed -i 's/\r$//' /opt/adiff/run.sh /opt/adiff/update.sh /opt/adiff/merge.mk /opt/adiff/gc.sh /usr/local/bin/merge_adiffs.py \
 && chmod +x /usr/local/bin/osmx /usr/local/bin/osmx-rs /usr/local/bin/osm \
    /usr/local/bin/merge_adiffs.py /opt/adiff/update.sh /opt/adiff/run.sh
WORKDIR /opt/adiff
CMD ["bash", "/opt/adiff/run.sh"]
