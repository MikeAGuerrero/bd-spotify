FROM python:3.13-slim

# Instalar cron en el sistema operativo.
RUN apt-get update \
    && apt-get install -y --no-install-recommends cron \
    && rm -rf /var/lib/apt/lists/*

# Instalar el gestor de dependencias de Python.
RUN pip install --no-cache-dir uv

ENV PYTHONUNBUFFERED=1

WORKDIR /app

# Instalar las dependencias bloqueadas del proyecto.
COPY pyproject.toml uv.lock ./

RUN uv sync --locked --no-install-project

# Incorporar los programas de Python.
COPY app_simulator/ app_simulator/
COPY ingestion/ ingestion/

# Instalar el horario de ejecución del processor.
RUN crontab ingestion/crontab