
"""Verificación independiente de los conteos de Spotify."""

import argparse
import json
import logging
import os
import sys

from collections import Counter
from datetime import datetime, timezone
from pathlib import Path
from uuid import UUID

import psycopg


# ==========================================================
# 1. CONFIGURACIÓN
# ==========================================================

MIN_PLAY_MS = 30_000

DEFAULT_SENT_LOG = Path("/app/logs/sent.log")

log = logging.getLogger("verify")


def setup_logging():

    logging.basicConfig(
        level=logging.INFO,
        format="%(levelname)s %(message)s",
        handlers=[
            logging.StreamHandler(sys.stdout)
        ],
    )


# ==========================================================
# 2. LECTURA INDEPENDIENTE DE LOS EVENTOS ORIGINALES
# ==========================================================

def read_originals(sent_path):

    originals = {}

    total_lines = 0
    duplicates = 0

    with sent_path.open(
        "r",
        encoding="utf-8",
    ) as file:

        for line_number, line in enumerate(file, start=1):

            total_lines += 1

            try:

                if not line.endswith("\n"):
                    raise ValueError(
                        "Línea final incompleta"
                    )

                event = json.loads(line)

                if not isinstance(event, dict):
                    raise ValueError(
                        "El evento no es un objeto JSON"
                    )

                expected_fields = {
                    "event_id",
                    "subscriber_id",
                    "song_id",
                    "played_at",
                    "ms_played",
                }

                if set(event) != expected_fields:
                    raise ValueError(
                        "Campos del evento incorrectos"
                    )

                event_id = event["event_id"]

                if not isinstance(event_id, str):
                    raise ValueError("event_id inválido")

                UUID(event_id)

                for field in (
                    "subscriber_id",
                    "song_id",
                    "ms_played",
                ):

                    if type(event[field]) is not int:
                        raise ValueError(
                            f"{field} debe ser entero"
                        )

                if event["ms_played"] < 0:
                    raise ValueError(
                        "ms_played no puede ser negativo"
                    )

                timestamp = datetime.fromisoformat(
                    event["played_at"]
                )

                if timestamp.utcoffset() is None:
                    raise ValueError(
                        "played_at no contiene zona horaria"
                    )

                if event_id in originals:

                    # Un duplicado idéntico no vuelve a contar.
                    if originals[event_id] != event:

                        raise ValueError(
                            f"Contenido conflictivo para {event_id}"
                        )

                    duplicates += 1

                    continue

                originals[event_id] = event

            except (
                ValueError,
                TypeError,
                KeyError,
                OverflowError,
            ) as error:

                raise ValueError(
                    f"Error en sent.log, línea {line_number}: "
                    f"{error}"
                ) from error

    if duplicates:

        log.warning(
            "Duplicados encontrados en sent.log: %s",
            duplicates,
        )

    if not originals:

        log.warning(
            "sent.log está vacío; no hay eventos "
            "para demostrar el funcionamiento del pipeline"
        )

    return originals, total_lines, duplicates


# ==========================================================
# 3. CONTEOS ESPERADOS
# ==========================================================

def build_expected(originals):

    by_song = Counter()
    by_subscriber = Counter()
    by_day = Counter()

    skips = 0

    for event in originals.values():

        if event["ms_played"] < MIN_PLAY_MS:

            skips += 1
            continue

        subscriber_id = event["subscriber_id"]

        song_id = event["song_id"]

        play_date = (
            datetime.fromisoformat(event["played_at"])
            .astimezone(timezone.utc)
            .date()
        )

        by_song[song_id] += 1

        by_subscriber[
            (subscriber_id, song_id)
        ] += 1

        by_day[
            (song_id, play_date)
        ] += 1

    return by_song, by_subscriber, by_day, skips


# ==========================================================
# 4. CONTEOS REALES DE POSTGRESQL
# ==========================================================

def read_database():

    with psycopg.connect(
        host=os.environ["POSTGRES_HOST"],
        dbname=os.environ["POSTGRES_DB"],
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        connect_timeout=10,
    ) as conn:

        # Consultar ambas tablas desde una misma instantánea.
        conn.execute("""
            SET TRANSACTION
                ISOLATION LEVEL REPEATABLE READ,
                READ ONLY
        """)

        catalog = dict(
            conn.execute("""
                SELECT song_id, title
                FROM songs
                ORDER BY song_id
            """).fetchall()
        )

        personal = {
            (subscriber_id, song_id): count

            for subscriber_id, song_id, count in conn.execute("""
                SELECT
                    subscriber_id,
                    song_id,
                    num_rep
                FROM subscriber_song_play
            """)
        }

        daily = {
            (song_id, play_date): count

            for song_id, play_date, count in conn.execute("""
                SELECT
                    song_id,
                    play_date,
                    num_rep
                FROM song_daily_play
            """)
        }

    personal_by_song = Counter()
    daily_by_song = Counter()

    for (_, song_id), count in personal.items():

        personal_by_song[song_id] += count

    for (song_id, _), count in daily.items():

        daily_by_song[song_id] += count

    return (
        catalog,
        personal,
        daily,
        personal_by_song,
        daily_by_song,
    )


# ==========================================================
# 5. RECONCILIACIÓN
# ==========================================================

def compare_counts(name, expected, actual):

    differences = 0

    all_keys = set(expected) | set(actual)

    for key in sorted(all_keys):

        expected_count = expected.get(key, 0)

        actual_count = actual.get(key, 0)

        if expected_count != actual_count:

            differences += 1

            log.error(
                "%s | llave=%s | esperado=%s | "
                "real=%s | diferencia=%+d",
                name,
                key,
                expected_count,
                actual_count,
                actual_count - expected_count,
            )

    if differences == 0:

        log.info("OK - %s", name)

    else:

        log.warning(
            "%s: %s llaves con diferencias",
            name,
            differences,
        )

    return differences


def report_by_song(
    catalog,
    expected,
    personal,
    daily,
):

    all_songs = (
        set(catalog)
        | set(expected)
        | set(personal)
        | set(daily)
    )

    log.info("")
    log.info("RECONCILIACIÓN POR CANCIÓN")
    log.info("-" * 84)

    log.info(
        "%-8s %-26s %10s %10s %10s %8s",
        "ID",
        "Canción",
        "Esperado",
        "Personal",
        "Diario",
        "Estado",
    )

    log.info("-" * 84)

    for song_id in sorted(all_songs):

        expected_count = expected.get(song_id, 0)

        personal_count = personal.get(song_id, 0)

        daily_count = daily.get(song_id, 0)

        status = (
            "OK"
            if expected_count == personal_count == daily_count
            else "FALLO"
        )

        log.info(
            "%-8s %-26s %10d %10d %10d %8s",
            song_id,
            catalog.get(song_id, "Desconocida")[:26],
            expected_count,
            personal_count,
            daily_count,
            status,
        )

    log.info("-" * 84)

    log.info(
        "%-35s %10d %10d %10d",
        "TOTAL",
        sum(expected.values()),
        sum(personal.values()),
        sum(daily.values()),
    )


# ==========================================================
# 6. PROGRAMA PRINCIPAL
# ==========================================================

def main():

    parser = argparse.ArgumentParser(
        description="Verificador de conteos de Spotify"
    )

    parser.add_argument(
        "--sent-log",
        type=Path,
        default=DEFAULT_SENT_LOG,
        help="Ruta del archivo de eventos originales",
    )

    args = parser.parse_args()

    setup_logging()

    log.info("=" * 60)
    log.info("SPOTIFY - VERIFICACIÓN DEL PIPELINE")
    log.info("=" * 60)

    try:

        log.info("Archivo de referencia: %s", args.sent_log)

        originals, total_lines, duplicates = (
            read_originals(args.sent_log)
        )

        (
            expected_song,
            expected_personal,
            expected_daily,
            skips,
        ) = build_expected(originals)

        (
            catalog,
            actual_personal,
            actual_daily,
            actual_personal_song,
            actual_daily_song,
        ) = read_database()

        log.info("")
        log.info("RESUMEN DE EVENTOS")
        log.info("Líneas en sent.log: %s", total_lines)
        log.info("Eventos únicos: %s", len(originals))
        log.info("Duplicados en sent.log: %s", duplicates)
        log.info("Skips únicos: %s", skips)
        log.info(
            "Reproducciones válidas: %s",
            sum(expected_song.values()),
        )

        report_by_song(
            catalog,
            expected_song,
            actual_personal_song,
            actual_daily_song,
        )

        log.info("")
        log.info("VALIDACIONES")

        results = [
            compare_counts(
                "Originales vs historial personal por canción",
                expected_song,
                actual_personal_song,
            ),
            compare_counts(
                "Originales vs historial diario por canción",
                expected_song,
                actual_daily_song,
            ),
            compare_counts(
                "Consistencia entre las dos tablas",
                actual_personal_song,
                actual_daily_song,
            ),
            compare_counts(
                "Conteos por suscriptor y canción",
                expected_personal,
                actual_personal,
            ),
            compare_counts(
                "Conteos por canción y fecha UTC",
                expected_daily,
                actual_daily,
            ),
        ]

        passed = sum(
            result == 0
            for result in results
        )

        log.info("")
        log.info("=" * 60)

        if passed == len(results):

            log.info(
                "RESULTADO: OK - %s DE %s VALIDACIONES APROBADAS",
                passed,
                len(results),
            )

            return 0

        log.error(
            "RESULTADO: FALLO - %s DE %s VALIDACIONES APROBADAS",
            passed,
            len(results),
        )

        return 1

    except Exception:

        log.exception(
            "RESULTADO: ERROR - No se completó la verificación"
        )

        return 2


if __name__ == "__main__":
    raise SystemExit(main())
