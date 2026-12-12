# Thin layer over the official llama.cpp CUDA 13 server image, pinned by digest.
# Adds a non-root user and an entrypoint that maps project settings to flags.
ARG BASE=ghcr.io/ggml-org/llama.cpp:server-cuda13-v1.1.1@sha256:48f9775defb9f661099330bd5ca1ffdfedb06d40a1ec27df3752c4381b4d24b0
FROM ${BASE}

ARG UID=1000
ARG GID=1000

USER root
RUN (getent group ${GID} || groupadd -g ${GID} lab) \
 && (getent passwd ${UID} >/dev/null || useradd -u ${UID} -g ${GID} -M -d /tmp -s /usr/sbin/nologin lab) \
 && mkdir -p /models && chown ${UID}:${GID} /models \
 && (command -v curl >/dev/null || (apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/*))

COPY --chmod=0755 entrypoint.sh /usr/local/bin/lab-entrypoint.sh

USER ${UID}:${GID}
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/lab-entrypoint.sh"]
