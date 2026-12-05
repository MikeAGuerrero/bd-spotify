
"""Procesamiento incremental de reproducciones de Spotify."""

import argparse
import fcntl
import json
import logging
import os
import re
import sqlite3
import time

from collections import Counter
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path

import psycopg


# ==========================================================
# 1. CONFIGURACIÓN
# ==========================================================

LOG_DIR = Path(os.getenv("LOG_DIR", "/app/logs"))
RAW_DIR = Path("/app/data/raw")
STATE_DIR = Path("/app/data/state")

MIN_PLAY_MS = 30_000

log = logging.getLogger("processor")


def setup_logging():

    LOG_DIR.mkdir(parents=True, exist_ok=True)

    logging.Formatter.converter = time.gmtime

    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
        datefmt="%Y-%m-%dT%H:%M:%S%z",
        handlers=[
            logging.FileHandler(
                LOG_DIR / "processor.log",
                encoding="utf-8",
            ),
            logging.StreamHandler(),
        ],
    )


def connect_db():

    return psycopg.connect(
        host=os.environ["POSTGRES_HOST"],
        dbname=os.environ["POSTGRES_DB"],
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        connect_timeout=10,
    )


# ==========================================================
# 2. ESTADO PERSISTENTE EN SQLITE
# ==========================================================

def initialize_state(state):

    state.execute("PRAGMA synchronous = FULL")

    with state:

        state.execute("""
            CREATE TABLE IF NOT EXISTS seen_events (
                event_id TEXT PRIMARY KEY NOT NULL
            )
        """)

        state.execute("""
            CREATE TABLE IF NOT EXISTS progress (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                byte_offset INTEGER NOT NULL,
                file_inode INTEGER,
                pending TEXT
            )
        """)

        state.execute("""
            INSERT OR IGNORE INTO progress (
                id, byte_offset, file_inode, pending
            )
            VALUES (1, 0, NULL, NULL)
        """)


def check_source(state, raw_path):

    offset, inode = state.execute("""
        SELECT byte_offset, file_inode
        FROM progress
        WHERE id = 1
    """).fetchone()

    info = raw_path.stat()

    if inode is not None and info.st_ino != inode:

        raise RuntimeError(
            "El archivo crudo fue reemplazado. "
            "Revisar el estado antes de continuar."
        )

    if info.st_size < offset:

        raise RuntimeError(
            "El archivo crudo es menor que el checkpoint"
        )


# ==========================================================
# 3. VALIDACIÓN Y TRANSFORMACIÓN
# ==========================================================

def parse_event(line):

    event = json.loads(line)

    if not isinstance(event, dict):
        raise ValueError("El evento no es un objeto JSON")

    event_id = event["event_id"]
    subscriber_id = event["subscriber_id"]
    song_id = event["song_id"]
    ms_played = event["ms_played"]
    played_at = event["played_at"]

    if not isinstance(event_id, str) or not event_id.strip():
        raise ValueError("event_id inválido")

    if type(subscriber_id) is not int:
        raise ValueError("subscriber_id inválido")

    if type(song_id) is not int:
        raise ValueError("song_id inválido")

    if type(ms_played) is not int or ms_played < 0:
        raise ValueError("ms_played inválido")

    if not isinstance(played_at, str):
        raise ValueError("played_at inválido")

    timestamp = datetime.fromisoformat(played_at)

    if timestamp.utcoffset() is None:
        raise ValueError("played_at no contiene zona horaria")

    play_date = (
        timestamp.astimezone(timezone.utc)
        .date()
        .isoformat()
    )

    return (
        event_id,
        subscriber_id,
        song_id,
        ms_played,
        play_date,
    )


# ==========================================================
# 4. CONSULTAS SQL
# ==========================================================

SELECT_SUBSCRIBER_COUNT = """
    SELECT num_rep
    FROM subscriber_song_play
    WHERE subscriber_id = %s AND song_id = %s
"""

SELECT_DAILY_COUNT = """
    SELECT num_rep
    FROM song_daily_play
    WHERE song_id = %s AND play_date = %s::date
"""

UPSERT_SUBSCRIBER = """
    INSERT INTO subscriber_song_play (
        subscriber_id, song_id, num_rep
    )
    VALUES (%s, %s, %s)
    ON CONFLICT (subscriber_id, song_id)
    DO UPDATE SET num_rep = EXCLUDED.num_rep
"""

UPSERT_DAILY = """
    INSERT INTO song_daily_play (
        song_id, play_date, num_rep
    )
    VALUES (%s, %s::date, %s)
    ON CONFLICT (song_id, play_date)
    DO UPDATE SET num_rep = EXCLUDED.num_rep
"""


def build_targets(conn, increments, query):

    targets = []

    for key, increment in sorted(increments.items()):

        row = conn.execute(query, key).fetchone()

        current = row[0] if row else 0

        targets.append([
            *key,
            current + increment,
        ])

    return targets


# ==========================================================
# 5. PREPARACIÓN DEL LOTE
# ==========================================================

def stage_batch(state, raw_path):

    offset, inode, pending = state.execute("""
        SELECT byte_offset, file_inode, pending
        FROM progress
        WHERE id = 1
    """).fetchone()

    if pending is not None:
        raise RuntimeError("Existe un lote pendiente")

    stats = {
        "read": 0,
        "valid": 0,
        "duplicates": 0,
        "skips": 0,
        "invalid": 0,
        "unknown_ids": 0,
    }

    subscriber_counts = Counter()
    daily_counts = Counter()

    with state, raw_path.open("rb") as raw, connect_db() as conn:

        info = os.fstat(raw.fileno())

        if inode is not None and inode != info.st_ino:
            raise RuntimeError("El archivo crudo cambió")

        if info.st_size < offset:
            raise RuntimeError("Checkpoint fuera del archivo")

        # Protección ante la pérdida del estado local.
        if inode is None:

            has_counts = conn.execute("""
                SELECT
                    EXISTS (
                        SELECT 1 FROM subscriber_song_play
                    )
                    OR EXISTS (
                        SELECT 1 FROM song_daily_play
                    )
            """).fetchone()[0]

            if has_counts:
                raise RuntimeError(
                    "Hay conteos existentes pero no hay "
                    "un checkpoint inicializado"
                )

        subscribers = {
            row[0]
            for row in conn.execute(
                "SELECT subscriber_id FROM subscribers"
            )
        }

        songs = {
            row[0]
            for row in conn.execute(
                "SELECT song_id FROM songs"
            )
        }

        # Limitar la corrida al tamaño observado al iniciar.
        snapshot_end = info.st_size

        raw.seek(offset)

        next_offset = offset

        while raw.tell() < snapshot_end:

            line_start = raw.tell()

            line = raw.readline(
                snapshot_end - line_start
            )

            # No avanzar sobre una línea incompleta.
            if not line.endswith(b"\n"):
                break

            next_offset = raw.tell()

            stats["read"] += 1

            # ----------------------------------------------
            # A. Validar el mensaje.
            # ----------------------------------------------

            try:

                (
                    event_id,
                    subscriber_id,
                    song_id,
                    ms_played,
                    play_date,
                ) = parse_event(line)

            except (
                ValueError,
                TypeError,
                KeyError,
                OverflowError,
            ) as error:

                stats["invalid"] += 1

                log.warning(
                    "Mensaje inválido en byte %s: %s",
                    line_start,
                    error,
                )

                continue

            # ----------------------------------------------
            # B. Deduplicar, incluso entre corridas.
            # ----------------------------------------------

            result = state.execute("""
                INSERT OR IGNORE INTO seen_events (event_id)
                VALUES (?)
            """, (event_id,))

            if result.rowcount == 0:

                stats["duplicates"] += 1
                continue

            # ----------------------------------------------
            # C. Filtrar skips.
            # ----------------------------------------------

            if ms_played < MIN_PLAY_MS:

                stats["skips"] += 1
                continue

            # ----------------------------------------------
            # D. Comprobar integridad referencial.
            # ----------------------------------------------

            if (
                subscriber_id not in subscribers
                or song_id not in songs
            ):

                stats["unknown_ids"] += 1

                log.warning(
                    "Evento %s descartado: IDs inexistentes",
                    event_id,
                )

                continue

            # ----------------------------------------------
            # E. Agregar reproducciones válidas.
            # ----------------------------------------------

            subscriber_counts[
                (subscriber_id, song_id)
            ] += 1

            daily_counts[
                (song_id, play_date)
            ] += 1

            stats["valid"] += 1

        if stats["read"] == 0:

            log.info(
                "Sin mensajes nuevos. Checkpoint=%s",
                offset,
            )

            return False

        # Calcular valores finales, no solo incrementos.
        batch = {
            "subscriber": build_targets(
                conn,
                subscriber_counts,
                SELECT_SUBSCRIBER_COUNT,
            ),
            "daily": build_targets(
                conn,
                daily_counts,
                SELECT_DAILY_COUNT,
            ),
            "stats": stats,
            "start_offset": offset,
            "end_offset": next_offset,
        }

        # Guardar identidades, avance y lote conjuntamente.
        state.execute("""
            UPDATE progress
            SET byte_offset = ?,
                file_inode = ?,
                pending = ?
            WHERE id = 1
        """, (
            next_offset,
            info.st_ino,
            json.dumps(batch),
        ))

    log.info(
        "Lote preparado: %s",
        json.dumps(stats),
    )

    return True


# ==========================================================
# 6. APLICACIÓN Y RECUPERACIÓN DEL LOTE
# ==========================================================

def apply_pending(state, args):

    pending = state.execute("""
        SELECT pending
        FROM progress
        WHERE id = 1
    """).fetchone()[0]

    if pending is None:
        return False

    batch = json.loads(pending)

    # Ambas tablas se actualizan en una sola transacción.
    with connect_db() as conn:

        with conn.cursor() as cursor:

            if batch["subscriber"]:

                cursor.executemany(
                    UPSERT_SUBSCRIBER,
                    batch["subscriber"],
                )

            # Fallo intencional para pruebas.
            if args.fail_before_commit:

                raise RuntimeError(
                    "FALLO SIMULADO antes del COMMIT"
                )

            if batch["daily"]:

                cursor.executemany(
                    UPSERT_DAILY,
                    batch["daily"],
                )

    # Al salir del with, PostgreSQL confirmó la transacción.

    # Fallo intencional para probar recuperación.
    if args.fail_after_commit:

        raise RuntimeError(
            "FALLO SIMULADO después del COMMIT"
        )

    # Marcar el lote como finalizado.
    with state:

        state.execute("""
            UPDATE progress
            SET pending = NULL
            WHERE id = 1
        """)

    log.info(
        "Lote aplicado: bytes=%s-%s; "
        "leídos=%s; válidos=%s; duplicados=%s; "
        "skips=%s; inválidos=%s; IDs inexistentes=%s",
        batch["start_offset"],
        batch["end_offset"],
        batch["stats"]["read"],
        batch["stats"]["valid"],
        batch["stats"]["duplicates"],
        batch["stats"]["skips"],
        batch["stats"]["invalid"],
        batch["stats"]["unknown_ids"],
    )

    return True


# ==========================================================
# 7. PROGRAMA PRINCIPAL
# ==========================================================

def main():

    parser = argparse.ArgumentParser(
        description="Processor de reproducciones"
    )

    failure = parser.add_mutually_exclusive_group()

    failure.add_argument(
        "--fail-before-commit",
        action="store_true",
    )

    failure.add_argument(
        "--fail-after-commit",
        action="store_true",
    )

    args = parser.parse_args()

    setup_logging()

    log.info("Inicio de corrida del processor")

    try:

        topic = os.environ["KAFKA_TOPIC"]

        if not re.fullmatch(r"[A-Za-z0-9._-]+", topic):
            raise ValueError("KAFKA_TOPIC inválido")

        STATE_DIR.mkdir(parents=True, exist_ok=True)

        raw_path = RAW_DIR / f"{topic}.log"

        state_path = STATE_DIR / f"{topic}.sqlite3"

        lock_path = STATE_DIR / f"{topic}.lock"

        with lock_path.open("a") as lock_file:

            try:

                fcntl.flock(
                    lock_file.fileno(),
                    fcntl.LOCK_EX | fcntl.LOCK_NB,
                )

            except BlockingIOError:

                log.warning(
                    "Otra corrida del processor sigue activa"
                )

                return 0

            if not raw_path.exists():

                if state_path.exists():
                    raise RuntimeError(
                        "Desapareció el archivo crudo"
                    )

                log.warning(
                    "El archivo crudo aún no existe: %s",
                    raw_path,
                )

                return 0

            with closing(
                sqlite3.connect(state_path)
            ) as state:

                initialize_state(state)

                check_source(state, raw_path)

                # Recuperar primero cualquier lote pendiente.
                if apply_pending(state, args):

                    log.info(
                        "Lote pendiente recuperado"
                    )

                # Procesar únicamente mensajes nuevos.
                if stage_batch(state, raw_path):

                    apply_pending(state, args)

        log.info("Corrida finalizada correctamente")

        return 0

    except KeyError as error:

        log.error(
            "Falta la variable de entorno: %s",
            error,
        )

        return 1

    except psycopg.OperationalError as error:

        log.error(
            "Error de conexión con PostgreSQL: %s",
            error,
        )

        return 1

    except Exception:

        log.exception("Error durante el procesamiento")

        return 1


if __name__ == "__main__":
    raise SystemExit(main())
