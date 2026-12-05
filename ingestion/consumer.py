
"""Consumidor de eventos de reproducción de Spotify."""

import fcntl
import logging
import os
import signal
import time

from pathlib import Path

from confluent_kafka import Consumer, KafkaError, KafkaException


# ==========================================================
# 1. CONFIGURACIÓN GENERAL
# ==========================================================

LOG_DIR = Path(os.getenv("LOG_DIR", "/app/logs"))
RAW_DIR = Path("/app/data/raw")

log = logging.getLogger("consumer")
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
                LOG_DIR / "consumer.log",
                encoding="utf-8",
            ),
            logging.StreamHandler(),
        ],
    )


def load_config():
    """Obtiene la configuración de Kafka."""

    config = {
        "bootstrap_servers": os.environ[
            "KAFKA_BOOTSTRAP_SERVERS"
        ],
        "topic": os.environ["KAFKA_TOPIC"],
        "group_id": os.getenv(
            "KAFKA_GROUP_ID",
            "ingestion",
        ),
    }

    for name, value in config.items():

        if not value.strip():
            raise ValueError(
                f"La configuración {name} está vacía"
            )

    return config


# ==========================================================
# 2. DETENCIÓN CONTROLADA
# ==========================================================

def request_stop(signum, frame):
    """Solicita detener el consumidor."""

    global stop_requested

    stop_requested = True


# ==========================================================
# 3. RECUPERACIÓN DEL ARCHIVO CRUDO
# ==========================================================

def recover_raw_file(raw_file):
    """Elimina únicamente una escritura final incompleta."""

    raw_file.seek(0, os.SEEK_END)

    end = raw_file.tell()

    if end == 0:
        return

    raw_file.seek(-1, os.SEEK_END)

    if raw_file.read(1) == b"\n":
        return

    # Buscar el último salto de línea completo.
    position = end

    while position > 0:

        start = max(0, position - 4096)

        raw_file.seek(start)

        chunk = raw_file.read(position - start)

        last_newline = chunk.rfind(b"\n")

        if last_newline != -1:

            truncate_at = start + last_newline + 1
            break

        position = start

    else:

        truncate_at = 0

    raw_file.truncate(truncate_at)
    raw_file.flush()

    os.fsync(raw_file.fileno())

    log.warning(
        "Escritura incompleta recuperada: %s bytes eliminados",
        end - truncate_at,
    )


# ==========================================================
# 4. PROGRAMA PRINCIPAL
# ==========================================================

def main():

    setup_logging()

    signal.signal(signal.SIGTERM, request_stop)
    signal.signal(signal.SIGINT, request_stop)

    consumer = None
    received = 0
    committed = 0

    try:

        config = load_config()

        RAW_DIR.mkdir(parents=True, exist_ok=True)

        raw_path = RAW_DIR / f"{config['topic']}.log"

        consumer = Consumer({
            "bootstrap.servers": config["bootstrap_servers"],
            "group.id": config["group_id"],
            "auto.offset.reset": "earliest",
            "allow.auto.create.topics": True,
            "enable.auto.commit": False,
            "enable.auto.offset.store": False,
        })

        # Abrir el archivo sin borrar su contenido.
        with raw_path.open("a+b") as raw_file:

            # Evitar dos escritores simultáneos.
            fcntl.flock(
                raw_file.fileno(),
                fcntl.LOCK_EX | fcntl.LOCK_NB,
            )

            recover_raw_file(raw_file)

            consumer.subscribe([config["topic"]])

            log.info(
                "Suscrito al tópico %s; grupo: %s; crudo: %s",
                config["topic"],
                config["group_id"],
                raw_path,
            )

            while not stop_requested:

                msg = consumer.poll(timeout=1.0)

                if msg is None:
                    continue

                # ------------------------------------------
                # A. Manejo de errores de Kafka.
                # ------------------------------------------

                if msg.error():

                    error = msg.error()

                    if error.code() == KafkaError.UNKNOWN_TOPIC_OR_PART:

                        log.warning(
                            "El tópico todavía no está disponible: %s",
                            error,
                        )

                        continue

                    if error.fatal():
                        raise KafkaException(error)

                    log.warning(
                        "Kafka reportó: %s",
                        error,
                    )

                    continue

                received += 1

                # ------------------------------------------
                # B. Obtener el mensaje original.
                # ------------------------------------------

                payload = msg.value()

                if payload is None:

                    raise ValueError(
                        "Kafka entregó un mensaje sin contenido"
                    )

                # ------------------------------------------
                # C. Guardar el mensaje en el crudo.
                # ------------------------------------------

                raw_file.write(payload + b"\n")
                raw_file.flush()

                os.fsync(raw_file.fileno())

                # ------------------------------------------
                # D. Confirmar el offset después de guardar.
                # ------------------------------------------

                offsets = consumer.commit(
                    message=msg,
                    asynchronous=False,
                )

                if not offsets:

                    raise RuntimeError(
                        "Kafka no confirmó el offset"
                    )

                for partition in offsets:

                    if partition.error is not None:

                        raise KafkaException(
                            partition.error
                        )

                committed += 1

                # ------------------------------------------
                # E. Registrar el resultado.
                # ------------------------------------------

                log.info(
                    "Guardado en el crudo "
                    "(partición %s, offset %s): %s",
                    msg.partition(),
                    msg.offset(),
                    payload.decode(
                        "utf-8",
                        errors="replace",
                    ),
                )

        return 0

    except KeyError as error:

        log.error(
            "Falta la variable de entorno: %s",
            error,
        )

        return 1

    except OSError:

        log.exception(
            "Error al abrir o escribir el archivo crudo"
        )

        return 1

    except Exception:

        log.exception(
            "Error inesperado en el consumer"
        )

        return 1

    finally:

        if consumer is not None:
            consumer.close()

        log.info(
            "Consumer finalizado: recibidos=%s, confirmados=%s",
            received,
            committed,
        )


if __name__ == "__main__":
    raise SystemExit(main())
