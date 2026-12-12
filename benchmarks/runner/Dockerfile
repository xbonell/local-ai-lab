# Small helper image: Hugging Face downloads + benchmark client.
# Keeps Python tooling off the host. Never uses the GPU.
FROM python:3.12-slim-bookworm

ARG UID=1000
ARG GID=1000
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1

COPY requirements.txt /opt/requirements.txt
RUN pip install -r /opt/requirements.txt

RUN groupadd -g ${GID} lab && useradd -u ${UID} -g ${GID} -d /tmp -M -s /usr/sbin/nologin lab \
 && mkdir -p /data/hf /models /work \
 && chown -R ${UID}:${GID} /data /models /work

COPY --chmod=0755 *.py /opt/lab/
USER lab
WORKDIR /work
ENTRYPOINT []
CMD ["python", "/opt/lab/bench.py", "--help"]
