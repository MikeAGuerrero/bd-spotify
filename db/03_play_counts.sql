-- ==========================================================
-- TAREA 4: REPRODUCCIONES CON KAFKA
-- Migración 03: Tablas de conteos de reproducciones
-- ==========================================================

BEGIN;

-- ----------------------------------------------------------
-- 1. Historial acumulado por suscriptor y canción
-- ----------------------------------------------------------

CREATE TABLE IF NOT EXISTS subscriber_song_play (
    subscriber_id INTEGER NOT NULL,
    song_id INTEGER NOT NULL,
    num_rep BIGINT NOT NULL,

    CONSTRAINT subscriber_song_play_pk
        PRIMARY KEY (subscriber_id, song_id),

    CONSTRAINT subscriber_song_play_subscriber_fk
        FOREIGN KEY (subscriber_id)
        REFERENCES subscribers (subscriber_id),

    CONSTRAINT subscriber_song_play_song_fk
        FOREIGN KEY (song_id)
        REFERENCES songs (song_id),

    CONSTRAINT subscriber_song_play_num_rep_check
        CHECK (num_rep > 0)
);

-- ----------------------------------------------------------
-- 2. Conteo diario de reproducciones por canción
-- ----------------------------------------------------------

CREATE TABLE IF NOT EXISTS song_daily_play (
    song_id INTEGER NOT NULL,
    play_date DATE NOT NULL,
    num_rep BIGINT NOT NULL,

    CONSTRAINT song_daily_play_pk
        PRIMARY KEY (song_id, play_date),

    CONSTRAINT song_daily_play_song_fk
        FOREIGN KEY (song_id)
        REFERENCES songs (song_id),

    CONSTRAINT song_daily_play_num_rep_check
        CHECK (num_rep > 0)
);

COMMIT;