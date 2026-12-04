
-- ============================================================
-- SPOTIFY - DATOS INICIALES
-- Tarea 3: Implementación de la base de datos
-- Fuente: Datos normalizados de Laura (Tarea 2)
-- ============================================================

-- ============================================================
-- NIVEL 1: TABLAS INDEPENDIENTES
-- ============================================================

-- 1. Catálogo de países
-- Fuente: Tablas B y D de Laura.
INSERT INTO countries (
    country_code,
    country_name
)
VALUES
    ('AR', 'Argentina'),
    ('CO', 'Colombia'),
    ('MX', 'México'),
    ('PR', 'Puerto Rico'),
    ('US', 'Estados Unidos');


-- 2. Catálogo de suscripciones
-- Fuente: Tabla A de Laura.
INSERT INTO subscriptions (
    subscription_name,
    monthly_price_mxn,
    has_ads
)
VALUES
    ('Gratuita', 0.00, TRUE),
    ('Premium', 129.00, FALSE),
    ('Familiar', 199.00, FALSE);

-- Dato sintético para cumplir el requisito de la Tarea 3:
-- una suscripción sin suscriptores.
INSERT INTO subscriptions (
    subscription_name,
    monthly_price_mxn,
    has_ads
)
VALUES
    ('Estudiantil', 69.00, FALSE);


-- 3. Catálogo de canciones
-- Fuente: Tabla B de Laura.
-- Las duraciones se convierten de mm:ss a segundos.
INSERT INTO songs (
    song_id,
    title,
    duration_seconds,
    genre
)
VALUES
    (101, 'Ella Baila Sola', 165, 'Regional mexicano'),
    (102, 'TQG', 197, 'Reguetón'),
    (103, 'Bzrp Music Sessions #53', 213, 'Pop latino'),
    (104, 'Flowers', 200, 'Pop'),
    (105, 'Kill Bill', 153, 'R&B'),
    (106, 'Tití Me Preguntó', 243, 'Reguetón'),
    (107, 'Me Porto Bonito', 178, 'Reguetón'),
    (108, 'Calor de Agosto', 185, 'Regional mexicano');


-- ============================================================
-- NIVEL 2: ENTIDADES DEPENDIENTES
-- ============================================================

-- 4. Catálogo de artistas
-- Fuente: Tabla B de Laura.
INSERT INTO artists (
    artist_id,
    name,
    country_code
)
VALUES
    ('A1', 'Karol G', 'CO'),
    ('A2', 'Shakira', 'CO'),
    ('A3', 'Miley Cyrus', 'US'),
    ('A4', 'SZA', 'US'),
    ('A5', 'Bizarrap', 'AR'),
    ('A6', 'Eslabon Armado', 'US'),
    ('A7', 'Peso Pluma', 'MX'),
    ('A8', 'Bad Bunny', 'PR'),
    ('A9', 'Chencho Corleone', 'PR'),
    ('A10', 'Los del Pitic', 'MX');

-- Dato sintético para cumplir el requisito de la Tarea 3:
-- un artista sin canciones ni álbumes asociados.
INSERT INTO artists (
    artist_id,
    name,
    country_code
)
VALUES
    ('A11', 'Adrian Trujillo', 'MX');


-- 5. Registro de suscriptores
-- Fuente: Tabla D de Laura.
-- subscriber_id es generado automáticamente por PostgreSQL.
INSERT INTO subscribers (
    subscriber_email,
    registered_at,
    subscription_name
)
VALUES
    ('ana@mail.com', '2025-11-02', 'Premium'),
    ('luis@mail.com', '2026-01-15', 'Gratuita'),
    ('marta@mail.com', '2026-05-20', 'Familiar'),
    ('diego@mail.com', '2026-09-01', 'Familiar');


-- ============================================================
-- NIVEL 3: ENTIDADES DEPENDIENTES
-- ============================================================

-- 6. Catálogo de álbumes
-- Fuente: Tabla C de Laura.
INSERT INTO albums (
    album_id,
    title,
    release_year,
    cover_path,
    artist_id
)
VALUES
    (201, 'Desvelado', 2023, 'desvelado.jpg', 'A6'),
    (202, 'Mañana Será Bonito', 2023, 'msb.jpg', 'A1'),
    (203, 'Endless Summer Vacation', 2023, 'esv.jpg', 'A3'),
    (204, 'SOS', 2022, 'sos.jpg', 'A4'),
    (205, 'Un Verano Sin Ti', 2022, 'uvst.jpg', 'A8'),
    (206, 'Las Mujeres Ya No Lloran', 2024, 'lmynl.jpg', 'A2');


-- 7. Perfiles de los suscriptores
-- Fuente: Tabla D de Laura.
-- Se recupera subscriber_id mediante el correo electrónico.
INSERT INTO profiles (
    subscriber_id,
    display_name,
    photo_path,
    country_code
)
SELECT
    s.subscriber_id,
    v.display_name,
    v.photo_path,
    v.country_code
FROM (
    VALUES
        ('ana@mail.com', 'anaruiz', 'a1.jpg', 'MX'),
        ('luis@mail.com', 'luis.s', 'l2.jpg', 'MX'),
        ('marta@mail.com', 'marta_g', NULL, 'AR'),
        ('diego@mail.com', 'diegol', 'd4.jpg', 'MX')
) AS v (
    subscriber_email,
    display_name,
    photo_path,
    country_code
)
LEFT JOIN subscribers AS s
    ON v.subscriber_email = s.subscriber_email;


-- 8. Bibliotecas de los suscriptores
-- Fuente: Tabla D de Laura.
-- Los identificadores L001-L004 provienen de la normalización.
INSERT INTO libraries (
    library_id,
    subscriber_id
)
SELECT
    v.library_id,
    s.subscriber_id
FROM (
    VALUES
        ('L001', 'ana@mail.com'),
        ('L002', 'luis@mail.com'),
        ('L003', 'marta@mail.com'),
        ('L004', 'diego@mail.com')
) AS v (
    library_id,
    subscriber_email
)
LEFT JOIN subscribers AS s
    ON v.subscriber_email = s.subscriber_email;


-- 9. Listas de reproducción
-- Fuente: Tabla A de Laura.
-- Se conservan los identificadores originales de las playlists.
INSERT INTO playlists (
    playlist_id,
    name,
    created_at,
    subscriber_id
)
SELECT
    v.playlist_id,
    v.name,
    v.created_at,
    s.subscriber_id
FROM (
    VALUES
        (10, 'Gym', DATE '2026-03-01', 'ana@mail.com'),
        (11, 'Para estudiar', DATE '2026-04-10', 'ana@mail.com'),
        (12, 'Gym', DATE '2026-05-02', 'luis@mail.com'),
        (13, 'Viaje', DATE '2026-06-15', 'marta@mail.com'),
        (14, 'Favoritas', DATE '2026-06-20', 'luis@mail.com')
) AS v (
    playlist_id,
    name,
    created_at,
    subscriber_email
)
LEFT JOIN subscribers AS s
    ON v.subscriber_email = s.subscriber_email;


-- ============================================================
-- NIVEL 4: TABLAS ASOCIATIVAS
-- ============================================================

-- 10. Créditos de artistas por canción
-- Fuente: Tabla B de Laura.
INSERT INTO song_artist (
    song_id,
    artist_id,
    role
)
VALUES
    (101, 'A6', 'principal'),
    (101, 'A7', 'feat.'),
    (102, 'A1', 'principal'),
    (102, 'A2', 'feat.'),
    (103, 'A5', 'principal'),
    (103, 'A2', 'feat.'),
    (104, 'A3', 'principal'),
    (105, 'A4', 'principal'),
    (106, 'A8', 'principal'),
    (107, 'A8', 'principal'),
    (107, 'A9', 'feat.'),
    (108, 'A10', 'principal');


-- 11. Canciones que pertenecen a un álbum
-- Fuente: Tabla C de Laura.
-- Se conservan los números de pista originales.
INSERT INTO song_album (
    album_id,
    song_id,
    track_number
)
VALUES
    (201, 101, 6),
    (202, 102, 6),
    (203, 104, 1),
    (204, 105, 2),
    (205, 107, 3),
    (205, 106, 4),
    (206, 103, 11),
    (206, 102, 12);


-- 12. Canciones incluidas en playlists
-- Fuente: Tabla A de Laura.
-- Se conservan las posiciones y fechas originales.
INSERT INTO playlist_song (
    playlist_id,
    song_id,
    position,
    added_at
)
VALUES
    (10, 101, 1, '2026-03-01'),
    (10, 102, 2, '2026-03-01'),
    (10, 103, 3, '2026-03-04'),
    (11, 104, 1, '2026-04-10'),
    (11, 101, 2, '2026-04-12'),
    (12, 102, 1, '2026-05-02'),
    (12, 105, 2, '2026-05-02'),
    (14, 103, 1, '2026-06-20'),
    (14, 104, 2, '2026-06-21'),
    (14, 102, 3, '2026-06-22');


-- 13. Canciones guardadas en bibliotecas
-- Fuente: Tabla D de Laura.
INSERT INTO library_song (
    library_id,
    song_id
)
VALUES
    ('L001', 102),
    ('L001', 104),
    ('L002', 103),
    ('L004', 101),
    ('L004', 108);


-- 14. Álbumes guardados en bibliotecas
-- Fuente: Tabla D de Laura.
INSERT INTO library_album (
    library_id,
    album_id
)
VALUES
    ('L001', 205),
    ('L002', 204),
    ('L002', 206);


-- ============================================================
-- FIN DE LA CARGA DE DATOS INICIALES
-- ============================================================
