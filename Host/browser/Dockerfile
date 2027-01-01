FROM python:3.13-slim-trixie@sha256:8ecf205d1da0963036b80808e1d91b2a92c6eb305ecf9e663b5b4934e33d0f1f
RUN apt-get update && apt-get install -y --no-install-recommends chromium fonts-liberation \
    && rm -rf /var/lib/apt/lists/*
RUN --mount=type=bind,source=.,target=/build pip install --find-links=/build --no-cache-dir playwright==1.62.0
ENV HOME=/tmp/home PYTHONDONTWRITEBYTECODE=1
COPY --chmod=0444 render.py inspection.py /opt/
USER 10001:10001
ENTRYPOINT ["python", "-I", "/opt/render.py"]
