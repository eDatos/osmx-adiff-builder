# Imagen adiff-builder (Custom-OSM / ISTAC)
# Compila/instala los TRES binarios del pipeline de augmented diffs SIN modificar su código:
#   - osmx     (C++, bdon/OSMExpress)   -> expand/query/update de la base OSMExpress (.osmx)
#   - osmx-rs  (Rust, jake-low/osmx-rs) -> augmented-diff --split  (crate publicado como "osmx")
#   - osm      (Rust, jake-low/osm-cli) -> osm replication <url>   (lista ficheros de replicación)
# Más: make, python3, xmlstarlet, curl (para los scripts blueprint de osmx-adiff-builder).

############################ Stage 1: osmx (C++) ############################
FROM debian:bookworm AS osmx-cpp
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    git ca-certificates cmake clang make \
    libbz2-dev zlib1g-dev libexpat1-dev libssl-dev python3-dev \
 && rm -rf /var/lib/apt/lists/*
# Sin pin upstream (OSMExpress no está en el Anexo A); clona main. El .osmx lo escribe SIEMPRE
# osmx (C++); osmx-rs solo lo lee (augmented-diff), minimizando riesgos de compatibilidad LMDB.
RUN git clone --recursive https://github.com/bdon/OSMExpress.git /src
WORKDIR /src
RUN cmake -DCMAKE_BUILD_TYPE=Release . && make -j"$(nproc)" osmx
# binario en /src/osmx

############################ Stage 2: tools Rust ############################
FROM rust:bookworm AS rust-tools
ENV DEBIAN_FRONTEND=noninteractive
# capnproto: codegen de osmx-rs (lib osmx); libxml2-dev/pkg-config/libclang: el binario osmx-rs
# depende del crate `libxml` (bindings a libxml2, vía bindgen).
RUN apt-get update && apt-get install -y --no-install-recommends \
    capnproto pkg-config libxml2-dev clang libclang-dev \
 && rm -rf /var/lib/apt/lists/*
# osmx-rs: el crate publicado "osmx" es SOLO librería (no tiene binario). El binario CLI vive en el
# miembro de workspace "bin" (paquete osmx-rs) -> hay que instalarlo desde git.
RUN cargo install --git https://github.com/jake-low/osmx-rs --tag v0.3.0 osmx-rs
# osm-cli: crate binario publicado (produce el binario "osm")
RUN cargo install osm-cli
# binarios en /usr/local/cargo/bin: osmx-rs, osm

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
COPY update.sh run.sh merge.mk /opt/adiff/
RUN chmod +x /usr/local/bin/osmx /usr/local/bin/osmx-rs /usr/local/bin/osm \
    /usr/local/bin/merge_adiffs.py /opt/adiff/update.sh /opt/adiff/run.sh
WORKDIR /opt/adiff
CMD ["bash", "/opt/adiff/run.sh"]
