# Execution sandbox for model-generated code (run with --network none, read-only,
# no capabilities, non-root). Only adds numpy, which HumanEval+ tests import.
FROM python:3.12-slim-bookworm
ENV PYTHONDONTWRITEBYTECODE=1 PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1
RUN pip install numpy==2.3.5
COPY --chmod=0644 grade.py /opt/grade.py
USER 65534:65534
ENTRYPOINT []
