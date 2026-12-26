# Image de l'exporter UE - construite par la CI (GitHub Actions) et publiée sur GHCR
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY ue_probe_exporter.py .

# Utilisateur non-root (bonne pratique de sécurité)
USER 10001
EXPOSE 9200
ENTRYPOINT ["python", "/app/ue_probe_exporter.py"]
