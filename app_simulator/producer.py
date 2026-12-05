
"""Simulador de reproducciones de Spotify."""

import argparse
import heapq
import json
import logging
import math
import os
import random
import signal
import time

from datetime import datetime, timedelta, timezone
from pathlib import Path
from uuid import uuid4

import psycopg
from confluent_kafka import Producer


# ==========================================================
# 1. CONFIGURACIÓN GENERAL
# ==========================================================

LOG_DIR = Path(os.getenv("LOG_DIR", "/app/logs"))
MIN_PLAY_MS = 30_000

log = logging.getLogger("producer")
stop_requested = False


def setup_logging():
    """Configura los registros de monitoreo."""

    LOG_DIR.mkdir(parents=True, exist_ok=True)

    logging.Formatter.converter = time.gmtime

    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
        datefmt="%Y-%m-%dT%H:%M:%S%z",
        handlers=[
            logging.FileHandler(
                LOG_DIR / "producer.log",
                encoding="utf-8",
            ),
            logging.StreamHandler(),
        ],
    )


def load_config():
    """Lee y valida las variables de entorno."""

    config = {
        "bootstrap_servers": os.environ[
            "KAFKA_BOOTSTRAP_SERVERS"
        ],
        "topic": os.environ["KAFKA_TOPIC"],
        "interval": float(
            os.environ["INTERVAL_SECONDS"]
        ),
        "skip_rate": float(
            os.environ["SKIP_RATE"]
        ),
        "duplicate_rate": float(
            os.environ["DUPLICATE_RATE"]
        ),
        "max_duplicate_delay": float(
            os.environ["MAX_DUPLICATE_DELAY_SECONDS"]
        ),
        "max_play_age_days": int(
            os.environ["MAX_PLAY_AGE_DAYS"]
        ),
    }

    if not math.isfinite(config["interval"]) or (
        config["interval"] <= 0
    ):
        raise ValueError(
            "INTERVAL_SECONDS debe ser positivo"
        )

    for name in ("skip_rate", "duplicate_rate"):
        if not 0 <= config[name] <= 1:
            raise ValueError(
                f"{name} debe estar entre 0 y 1"
            )

    if not 0 <= config["max_duplicate_delay"] <= 300:
        raise ValueError(
            "El retraso máximo debe estar entre 0 y 300"
        )

    if config["max_play_age_days"] < 0:
        raise ValueError(
            "MAX_PLAY_AGE_DAYS no puede ser negativo"
        )

    if not config["topic"].strip():
        raise ValueError("KAFKA_TOPIC no puede estar vacío")

    return config


# ==========================================================
# 2. CONSULTA DEL CATÁLOGO
# ==========================================================

def read_catalog():
    """Obtiene los identificadores existentes en PostgreSQL."""

    with psycopg.connect(
        host=os.environ["POSTGRES_HOST"],
        dbname=os.environ["POSTGRES_DB"],
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        connect_timeout=10,
    ) as conn:

        subscribers = conn.execute(
            """
            SELECT subscriber_id
            FROM subscribers
            ORDER BY subscriber_id
            """
        ).fetchall()

        songs = conn.execute(
            """
            SELECT song_id, duration_seconds
            FROM songs
            ORDER BY song_id
            """
        ).fetchall()

    subscriber_ids = [
        row[0] for row in subscribers
    ]

    if not subscriber_ids or not songs:
        raise ValueError(
            "El catálogo de suscriptores o canciones está vacío"
        )

    log.info(
        "Catálogo cargado: %s suscriptores, %s canciones",
        len(subscriber_ids),
        len(songs),
    )

    return subscriber_ids, songs


# ==========================================================
# 3. GENERACIÓN DE EVENTOS
# ==========================================================

def generate_event(subscriber_ids, songs, config):
    """Genera una reproducción original."""

    subscriber_id = random.choice(subscriber_ids)

    song_id, duration_seconds = random.choice(songs)

    duration_ms = duration_seconds * 1000

    # Simular una reproducción válida o un skip.
    is_skip = (
        random.random() < config["skip_rate"]
        or duration_ms < MIN_PLAY_MS
    )

    if is_skip:
        ms_played = random.randint(
            0,
            min(MIN_PLAY_MS - 1, duration_ms),
        )

    else:
        ms_played = random.randint(
            MIN_PLAY_MS,
            duration_ms,
        )

    # Simular reproducciones realizadas sin conexión.
    max_age_seconds = (
        config["max_play_age_days"] * 86_400
    )

    played_at = (
        datetime.now(timezone.utc)
        - timedelta(
            seconds=random.uniform(
                0,
                max_age_seconds,
            )
        )
    )

    return {
        "event_id": str(uuid4()),
        "subscriber_id": subscriber_id,
        "song_id": song_id,
        "played_at": played_at.isoformat(),
        "ms_played": ms_played,
    }


# ==========================================================
# 4. PUBLICACIÓN EN KAFKA
# ==========================================================

def publish_event(producer, topic, payload):
    """Publica un mensaje y comprueba su confirmación."""

    delivery_errors = []
    delivered = []

    def delivery_report(error, message):

        if error is not None:
            delivery_errors.append(error)

        else:
            delivered.append(message.offset())

    producer.produce(
        topic,
        value=payload.encode("utf-8"),
        on_delivery=delivery_report,
    )

    pending = producer.flush(12)

    if pending:
        raise RuntimeError(
            "Kafka no confirmó todos los mensajes pendientes"
        )

    if delivery_errors:
        raise RuntimeError(
            f"Error de entrega: {delivery_errors[0]}"
        )

    if not delivered:
        raise RuntimeError(
            "No se recibió confirmación de Kafka"
        )

    return delivered[0]


# ==========================================================
# 5. DETENCIÓN CONTROLADA
# ==========================================================

def request_stop(signum, frame):
    """Solicita terminar el productor de forma ordenada."""

    global stop_requested

    stop_requested = True


# ==========================================================
# 6. PROGRAMA PRINCIPAL
# ==========================================================

def main():

    parser = argparse.ArgumentParser(
        description="Productor de reproducciones de Spotify"
    )

    parser.add_argument(
        "--max-events",
        type=int,
        default=None,
        help="Cantidad máxima de originales para pruebas",
    )

    args = parser.parse_args()

    if args.max_events is not None and args.max_events <= 0:
        parser.error("--max-events debe ser positivo")

    setup_logging()

    signal.signal(signal.SIGTERM, request_stop)
    signal.signal(signal.SIGINT, request_stop)

    try:

        config = load_config()

        subscriber_ids, songs = read_catalog()

        producer = Producer({
            "bootstrap.servers": config["bootstrap_servers"],
            "enable.idempotence": True,
            "acks": "all",
            "message.timeout.ms": 10_000,
        })

        # Cola de duplicados pendientes.
        pending_duplicates = []

        originals_sent = 0
        duplicates_sent = 0

        next_original = time.monotonic()

        log.info(
            "Producer iniciado. Tópico: %s",
            config["topic"],
        )

        with open(
            LOG_DIR / "sent.log",
            mode="a",
            encoding="utf-8",
        ) as sent_file:

            while not stop_requested:

                now = time.monotonic()

                # ------------------------------------------
                # A. Publicar duplicados cuyo plazo llegó.
                # ------------------------------------------

                if (
                    pending_duplicates
                    and pending_duplicates[0][0] <= now
                ):

                    _, payload = heapq.heappop(
                        pending_duplicates
                    )

                    offset = publish_event(
                        producer,
                        config["topic"],
                        payload,
                    )

                    duplicates_sent += 1

                    log.info(
                        "Duplicado enviado (offset %s): %s",
                        offset,
                        payload,
                    )

                    continue

                # ------------------------------------------
                # B. Determinar si generamos más originales.
                # ------------------------------------------

                can_generate = (
                    args.max_events is None
                    or originals_sent < args.max_events
                )

                if can_generate and now >= next_original:

                    event = generate_event(
                        subscriber_ids,
                        songs,
                        config,
                    )

                    payload = json.dumps(
                        event,
                        ensure_ascii=False,
                    )

                    offset = publish_event(
                        producer,
                        config["topic"],
                        payload,
                    )

                    # Registrar únicamente originales
                    # confirmados por Kafka.
                    sent_file.write(payload + "\n")
                    sent_file.flush()
                    os.fsync(sent_file.fileno())

                    originals_sent += 1

                    log.info(
                        "Enviado (offset %s): %s",
                        offset,
                        payload,
                    )

                    # Decidir si habrá un duplicado.
                    if (
                        random.random()
                        < config["duplicate_rate"]
                    ):

                        delay = random.uniform(
                            0,
                            config["max_duplicate_delay"],
                        )

                        heapq.heappush(
                            pending_duplicates,
                            (
                                time.monotonic() + delay,
                                payload,
                            ),
                        )

                        log.info(
                            "Duplicado programado: %s en %.2f s",
                            event["event_id"],
                            delay,
                        )

                    next_original = (
                        time.monotonic()
                        + config["interval"]
                    )

                elif not can_generate and not pending_duplicates:

                    # Terminar una ejecución limitada de prueba.
                    break

                else:

                    # Evitar consumir CPU innecesariamente.
                    time.sleep(0.1)

        log.info(
            "Producer finalizado: originales=%s, duplicados=%s, "
            "duplicados pendientes descartados=%s",
            originals_sent,
            duplicates_sent,
            len(pending_duplicates),
        )

        return 0

    except KeyError as error:

        log.error(
            "Falta la variable de entorno: %s",
            error,
        )

        return 1

    except psycopg.OperationalError as error:

        log.error(
            "No se pudo conectar a PostgreSQL: %s",
            error,
        )

        return 1

    except ValueError as error:

        log.error("Configuración inválida: %s", error)

        return 1

    except Exception:

        log.exception("Error inesperado en el producer")

        return 1


if __name__ == "__main__":
    raise SystemExit(main())
