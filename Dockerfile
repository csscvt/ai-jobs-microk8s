# Image du dashboard (base python legere)
FROM python:3.12-slim
WORKDIR /app

# d'abord les dependances (comme ca Docker garde ce bout en cache)
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# puis le code et le CSV
COPY app/ /app/
COPY data/ /app/data/

# numero de version affiche sur la page (docker build --build-arg APP_VERSION=1.1)
ARG APP_VERSION=1.0
ENV APP_VERSION=$APP_VERSION

EXPOSE 8000
# gunicorn = serveur web "de prod" pour Flask, 2 workers
# --preload : le CSV est charge une seule fois avant de lancer les workers
CMD ["gunicorn", "--workers", "2", "--preload", "--bind", "0.0.0.0:8000", "app:app"]
