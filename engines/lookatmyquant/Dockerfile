# LookAtMyQuant CUDA runtime (lamq serve --device cuda).
# Torch wheels bundle the CUDA runtime libraries; the host only supplies the
# driver through CDI. Triton needs a C compiler at runtime to build its
# launcher stubs, hence build-essential.
FROM python:3.12-slim-bookworm

ARG LAMQ_REF=ada41de0b251c09397e29be3fc2c555fbd6c23c7
ARG TORCH_VERSION=2.14.0
ARG TORCH_INDEX=https://download.pytorch.org/whl/cu130
ARG UID=1000
ARG GID=1000

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential git ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# Torch first, from the CUDA 13.0 index (driver 620 / CUDA 13.5 is compatible).
RUN pip install "torch==${TORCH_VERSION}" --index-url "${TORCH_INDEX}"

# LookAtMyQuant pinned to a commit; its [cuda] extra pins transformers/safetensors.
RUN pip install "lookatmyquant[cuda] @ git+https://github.com/ShinMegamiBoson/lookatmyquant.git@${LAMQ_REF}" \
 && pip freeze > /opt/requirements.lock \
 && echo "${LAMQ_REF}" > /opt/lamq-ref

RUN groupadd -g ${GID} lab && useradd -u ${UID} -g ${GID} -d /data/home -M -s /usr/sbin/nologin lab \
 && mkdir -p /data/hf /data/cache /data/home \
 && chown -R ${UID}:${GID} /data

ENV HF_HOME=/data/hf \
    HF_HUB_DISABLE_TELEMETRY=1 \
    XDG_CACHE_HOME=/data/cache \
    TRITON_CACHE_DIR=/data/cache/triton \
    TORCHINDUCTOR_CACHE_DIR=/data/cache/inductor \
    HOME=/data/home

COPY --chmod=0755 entrypoint.sh /usr/local/bin/entrypoint.sh

USER lab
WORKDIR /data/home
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
