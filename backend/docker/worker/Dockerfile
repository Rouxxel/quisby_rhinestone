#############################################################################
### Quisby-Rhinestone sandbox worker image
### Dramatiq consumer + Playwright/Chromium, non-root, no control-plane code
###
### Build from the backend/ directory:
###   docker build -f docker/worker/Dockerfile -t quisby-rhinestone-worker .
#############################################################################

# Base image version must match playwright==<version> in requirements-worker.txt
FROM mcr.microsoft.com/playwright/python:v1.65.2-noble

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PATH="/opt/venv/bin:$PATH"

RUN apt-get update     && apt-get install -y --no-install-recommends python3-venv     && rm -rf /var/lib/apt/lists/*

COPY requirements.txt requirements-worker.txt /tmp/
RUN python3 -m venv /opt/venv && pip install --upgrade "pip==26.3" "setuptools==84.2.1" && pip install -r /tmp/requirements-worker.txt && rm /tmp/requirements*.txt && rm -rf /usr/share/python-wheels

WORKDIR /app
# The worker only needs configuration, models, policy, state, and worker code (no API routers or entry point)
COPY --chown=root:root src ./src
RUN rm -rf ./src/api_endpoints

# Chromium's sandbox requires a non-root user (and the seccomp profile in docker/worker/)
USER pwuser

CMD ["dramatiq", "src.worker.actors", "--processes", "1", "--threads", "1"]
