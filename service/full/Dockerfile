FROM python:3.12-slim-bookworm@sha256:632b142d1919e68b62ff253ce73cec78dc0ea7ae7809f096f50e36311ac3d0b2
LABEL org.opencontainers.image.title="Identixia Face SDK" \
      org.opencontainers.image.version="2.0.4" \
      org.opencontainers.image.source="https://github.com/identixia-IDV/identixia-face-samples" \
      org.opencontainers.image.documentation="https://docs.identixia.com/facesdk/products/service-full"
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 HOME=/tmp
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends libgomp1 libstdc++6 \
    && rm -rf /var/lib/apt/lists/*
COPY requirements.txt ./
RUN pip install --no-cache-dir --disable-pip-version-check -r requirements.txt
COPY docker/config.yaml project.json ./
COPY scripts/fetch_models.py scripts/fetch_sdk.py scripts/get_machine_code.py ./scripts/
COPY app.py ./
RUN python scripts/fetch_sdk.py && python -c 'from identixia_facesdk import FaceSDK,library_for; from pathlib import Path; FaceSDK(library_for(Path("/app/sdk")))'
COPY index.html active.js liveness-client.js liveness_server.py ./
COPY theme/ ./theme/
COPY docker/notices/ ./notices/
COPY docker/models.json docker/container.py ./
USER 10001:10001
EXPOSE 9470
HEALTHCHECK --interval=30s --timeout=10s --start-period=15m --retries=3 CMD ["python","container.py","health"]
ENTRYPOINT ["python","container.py"]
CMD ["serve"]
