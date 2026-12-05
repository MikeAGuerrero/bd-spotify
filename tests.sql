
-- ============================================================
-- SPOTIFY - CONSULTAS Y PRUEBAS
-- Tarea 3: Implementación de la base de datos
-- Motor: PostgreSQL 18
-- ============================================================

-- ============================================================
-- SECCION A: PREGUNTAS DE NEGOCIO DE LAURA
-- ============================================================

\echo ''
\echo '============================================================'
\echo 'SECCION A: PREGUNTAS DE NEGOCIO'
\echo '============================================================'


-- ------------------------------------------------------------
-- Pregunta 1.
-- ¿Qué canciones tiene la playlist 10, en orden,
-- y quiénes son sus artistas?
-- ------------------------------------------------------------

\echo ''
\echo 'PREGUNTA 1: Canciones y artistas de la playlist 10'

SELECT
    ps.position,
    s.song_id,
    s.title,
    STRING_AGG(
        a.name,
        ', ' ORDER BY
            CASE WHEN sa.role = 'principal' THEN 0 ELSE 1 END,
            a.artist_id
    ) AS artists
FROM playlist_song AS ps
JOIN songs AS s
    ON ps.song_id = s.song_id
JOIN song_artist AS sa
    ON s.song_id = sa.song_id
JOIN artists AS a
    ON sa.artist_id = a.artist_id
WHERE ps.playlist_id = 10
GROUP BY ps.position, s.song_id, s.title
ORDER BY ps.position;


-- ------------------------------------------------------------
-- Pregunta 2.
-- ¿Cuántos suscriptores tiene cada suscripción?
-- Incluir las suscripciones sin usuarios.
-- ------------------------------------------------------------

\echo ''
\echo 'PREGUNTA 2: Suscriptores por plan'

SELECT
    s.subscription_name,
    COUNT(u.subscriber_id) AS total_subscribers
FROM subscriptions AS s
LEFT JOIN subscribers AS u
    ON s.subscription_name = u.subscription_name
GROUP BY s.subscription_name
ORDER BY total_subscribers DESC, s.subscription_name;


-- ------------------------------------------------------------
-- Pregunta 3.
-- ¿Qué canciones no están en ningún álbum?
-- ------------------------------------------------------------

\echo ''
\echo 'PREGUNTA 3: Canciones sin album'

SELECT
    s.song_id,
    s.title
FROM songs AS s
WHERE NOT EXISTS (
    SELECT 1
    FROM song_album AS sa
    WHERE sa.song_id = s.song_id
)
ORDER BY s.song_id;


-- ------------------------------------------------------------
-- Pregunta 4.
-- ¿Qué tiene guardado cada suscriptor en su biblioteca,
-- tanto canciones como álbumes?
-- ------------------------------------------------------------

\echo ''
\echo 'PREGUNTA 4: Contenido de las bibliotecas'

WITH saved_songs AS (
    SELECT
        ls.library_id,
        STRING_AGG(
            s.title,
            ', ' ORDER BY s.song_id
        ) AS songs
    FROM library_song AS ls
    JOIN songs AS s
        ON ls.song_id = s.song_id
    GROUP BY ls.library_id
),
saved_albums AS (
    SELECT
        la.library_id,
        STRING_AGG(
            a.title,
            ', ' ORDER BY a.album_id
        ) AS albums
    FROM library_album AS la
    JOIN albums AS a
        ON la.album_id = a.album_id
    GROUP BY la.library_id
)
SELECT
    u.subscriber_id,
    u.subscriber_email,
    l.library_id,
    COALESCE(ss.songs, 'Sin canciones') AS saved_songs,
    COALESCE(sa.albums, 'Sin albumes') AS saved_albums
FROM subscribers AS u
JOIN libraries AS l
    ON u.subscriber_id = l.subscriber_id
LEFT JOIN saved_songs AS ss
    ON l.library_id = ss.library_id
LEFT JOIN saved_albums AS sa
    ON l.library_id = sa.library_id
ORDER BY u.subscriber_id;


-- ==========================================================
-- A5. ¿Cuál es la canción más escuchada?
-- ==========================================================

\echo 'A5. Cancion mas escuchada historicamente'

SELECT
    s.song_id,
    s.title,
    SUM(p.num_rep) AS total_reproducciones
FROM song_daily_play p
INNER JOIN songs s
    ON s.song_id = p.song_id
GROUP BY
    s.song_id,
    s.title
ORDER BY
    total_reproducciones DESC,
    s.song_id ASC
LIMIT 1;

-- ==========================================================
-- A6. Top 100 de la ultima semana completa en UTC
-- ==========================================================

\echo 'A6. Top 100 semanal'

WITH limites AS (
    SELECT
        DATE_TRUNC(
            'week',
            CURRENT_TIMESTAMP AT TIME ZONE 'UTC'
        )::DATE AS lunes_actual
)
SELECT
    s.song_id,
    s.title,
    SUM(p.num_rep) AS total_reproducciones
FROM song_daily_play p
INNER JOIN songs s
    ON s.song_id = p.song_id
CROSS JOIN limites l
WHERE p.play_date >= l.lunes_actual - 7
  AND p.play_date < l.lunes_actual
GROUP BY
    s.song_id,
    s.title
ORDER BY
    total_reproducciones DESC,
    s.song_id ASC
LIMIT 100;


-- ==========================================================
-- A7. Top 20 historico de un suscriptor
-- ==========================================================

\echo 'A7. Top 20 personal'

-- Utilizar el suscriptor indicado al ejecutar psql.
-- Si no se indica ninguno, elegir el primer ID existente.

\if :{?top_subscriber_id}
    \echo 'Utilizando el suscriptor indicado'
\else
    SELECT MIN(subscriber_id) AS top_subscriber_id
    FROM subscribers
    \gset
\endif

\echo 'Subscriber ID:' :top_subscriber_id

SELECT
    s.song_id,
    s.title,
    p.num_rep AS total_reproducciones
FROM subscriber_song_play p
INNER JOIN songs s
    ON s.song_id = p.song_id
WHERE p.subscriber_id = :top_subscriber_id
ORDER BY
    total_reproducciones DESC,
    s.song_id ASC
LIMIT 20;


-- ============================================================
-- FIN DE LA SECCION A
-- ============================================================


-- ============================================================
-- SECCION B: PRUEBAS DE INTEGRIDAD
-- ============================================================

\echo ''
\echo '============================================================'
\echo 'SECCION B: PRUEBAS DE INTEGRIDAD'
\echo '============================================================'

DO $$
BEGIN

    -- --------------------------------------------------------
    -- B1. Violacion de PRIMARY KEY
    -- Regla: cada cancion debe tener un identificador unico.
    -- --------------------------------------------------------

    BEGIN
        INSERT INTO songs (
            song_id, title, duration_seconds, genre
        )
        VALUES (
            101, 'Cancion de prueba', 180, 'Pop'
        );

        RAISE EXCEPTION 'FALLO B1: se permitio una PK duplicada.';

    EXCEPTION
        WHEN unique_violation THEN
            RAISE NOTICE 'PASS B1: PRIMARY KEY [%]', SQLSTATE;
    END;


    -- --------------------------------------------------------
    -- B2. Violacion de FOREIGN KEY
    -- Regla: una playlist solo puede contener canciones
    -- existentes en el catalogo.
    -- --------------------------------------------------------

    BEGIN
        INSERT INTO playlist_song (
            playlist_id, song_id, position, added_at
        )
        VALUES (
            13, 999999, 1, CURRENT_DATE
        );

        RAISE EXCEPTION 'FALLO B2: se permitio una FK invalida.';

    EXCEPTION
        WHEN foreign_key_violation THEN
            RAISE NOTICE 'PASS B2: FOREIGN KEY [%]', SQLSTATE;
    END;


    -- --------------------------------------------------------
    -- B3. Violacion de UNIQUE
    -- Regla: dos suscriptores no pueden compartir correo.
    -- --------------------------------------------------------

    BEGIN
        UPDATE subscribers
        SET subscriber_email = 'ana@mail.com'
        WHERE subscriber_email = 'luis@mail.com';

        RAISE EXCEPTION 'FALLO B3: se permitio un correo duplicado.';

    EXCEPTION
        WHEN unique_violation THEN
            RAISE NOTICE 'PASS B3: UNIQUE [%]', SQLSTATE;
    END;


    -- --------------------------------------------------------
    -- B4. Violacion de NOT NULL
    -- Regla: toda cancion debe tener un genero registrado.
    -- --------------------------------------------------------

    BEGIN
        UPDATE songs
        SET genre = NULL
        WHERE song_id = 101;

        RAISE EXCEPTION 'FALLO B4: se permitio un genero NULL.';

    EXCEPTION
        WHEN not_null_violation THEN
            RAISE NOTICE 'PASS B4: NOT NULL [%]', SQLSTATE;
    END;


    -- --------------------------------------------------------
    -- B5. Violacion de CHECK
    -- Regla: la duracion de una cancion debe ser positiva.
    -- --------------------------------------------------------

    BEGIN
        UPDATE songs
        SET duration_seconds = 0
        WHERE song_id = 101;

        RAISE EXCEPTION 'FALLO B5: se permitio una duracion invalida.';

    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'PASS B5: CHECK [%]', SQLSTATE;
    END;


    -- --------------------------------------------------------
    -- B6. Violacion de PRIMARY KEY compuesta
    -- Regla: una cancion no puede guardarse dos veces
    -- en la misma biblioteca.
    -- --------------------------------------------------------

    BEGIN
        INSERT INTO library_song (
            library_id, song_id
        )
        VALUES (
            'L001', 102
        );

        RAISE EXCEPTION 'FALLO B6: se permitio una asociacion duplicada.';

    EXCEPTION
        WHEN unique_violation THEN
            RAISE NOTICE 'PASS B6: PRIMARY KEY compuesta [%]', SQLSTATE;
    END;


    -- --------------------------------------------------------
    -- B7. Violacion de UNIQUE compuesta
    -- Regla: dos canciones no pueden ocupar la misma
    -- posicion dentro de una playlist.
    -- --------------------------------------------------------

    BEGIN
        INSERT INTO playlist_song (
            playlist_id, song_id, position, added_at
        )
        VALUES (
            10, 105, 1, CURRENT_DATE
        );

        RAISE EXCEPTION 'FALLO B7: se permitio una posicion duplicada.';

    EXCEPTION
        WHEN unique_violation THEN
            RAISE NOTICE 'PASS B7: UNIQUE compuesta [%]', SQLSTATE;
    END;


    -- --------------------------------------------------------
    -- B8. Violacion de FOREIGN KEY mediante DELETE
    -- Regla: no se puede eliminar una suscripcion mientras
    -- existan suscriptores que la referencien.
    -- --------------------------------------------------------

    BEGIN
        DELETE FROM subscriptions
        WHERE subscription_name = 'Premium';

        RAISE EXCEPTION 'FALLO B8: se elimino una suscripcion referenciada.';

    EXCEPTION
        WHEN foreign_key_violation THEN
            RAISE NOTICE 'PASS B8: FOREIGN KEY en DELETE [%]', SQLSTATE;
    END;


    RAISE NOTICE 'RESULTADO: 8 de 8 pruebas de integridad aprobadas.';

END;
$$;


-- ============================================================
-- VERIFICACION POSTERIOR A LAS PRUEBAS
-- ============================================================

\echo ''
\echo 'VERIFICACION: Estado de los datos originales'

SELECT
    song_id,
    title,
    duration_seconds,
    genre
FROM songs
WHERE song_id = 101;

SELECT
    subscriber_id,
    subscriber_email,
    subscription_name
FROM subscribers
ORDER BY subscriber_id;

SELECT
    subscription_name,
    monthly_price_mxn
FROM subscriptions
ORDER BY monthly_price_mxn;

SELECT
    SUM(registros) AS total_registros
FROM (
    SELECT COUNT(*) AS registros FROM countries
    UNION ALL
    SELECT COUNT(*) FROM subscriptions
    UNION ALL
    SELECT COUNT(*) FROM songs
    UNION ALL
    SELECT COUNT(*) FROM artists
    UNION ALL
    SELECT COUNT(*) FROM subscribers
    UNION ALL
    SELECT COUNT(*) FROM albums
    UNION ALL
    SELECT COUNT(*) FROM profiles
    UNION ALL
    SELECT COUNT(*) FROM libraries
    UNION ALL
    SELECT COUNT(*) FROM playlists
    UNION ALL
    SELECT COUNT(*) FROM song_artist
    UNION ALL
    SELECT COUNT(*) FROM song_album
    UNION ALL
    SELECT COUNT(*) FROM playlist_song
    UNION ALL
    SELECT COUNT(*) FROM library_song
    UNION ALL
    SELECT COUNT(*) FROM library_album
) AS inventory;


-- ============================================================
-- FIN DE LA SECCION B
-- ============================================================


-- ============================================================
-- SECCION C: TRANSACCIONES
-- ============================================================

\echo ''
\echo '============================================================'
\echo 'SECCION C: TRANSACCIONES'
\echo '============================================================'


-- ------------------------------------------------------------
-- C1. Registro exitoso de un suscriptor
-- Regla: suscriptor, perfil y biblioteca deben crearse juntos.
-- ------------------------------------------------------------

\echo ''
\echo 'C1: Registro exitoso de un suscriptor'

-- Estado inicial.
SELECT
    (SELECT COUNT(*) FROM subscribers) AS subscribers,
    (SELECT COUNT(*) FROM profiles) AS profiles,
    (SELECT COUNT(*) FROM libraries) AS libraries;


BEGIN;

-- 1. Registrar al suscriptor y recuperar su identificador.
INSERT INTO subscribers (
    subscriber_email,
    registered_at,
    subscription_name
)
VALUES (
    'yo_merengues@gmail.com',
    CURRENT_DATE,
    'Premium'
)
RETURNING subscriber_id
\gset reg_

-- 2. Crear su perfil.
INSERT INTO profiles (
    subscriber_id,
    display_name,
    photo_path,
    country_code
)
VALUES (
    :reg_subscriber_id,
    'yo_merengues',
    NULL,
    'MX'
);

-- 3. Crear su biblioteca.
INSERT INTO libraries (
    library_id,
    subscriber_id
)
VALUES (
    'LMIA01',
    :reg_subscriber_id
);

COMMIT;


-- Verificar que las tres inserciones fueron confirmadas.
\echo 'C1: Verificacion posterior al COMMIT'

SELECT
    s.subscriber_id,
    s.subscriber_email,
    p.display_name,
    l.library_id
FROM subscribers AS s
JOIN profiles AS p
    ON s.subscriber_id = p.subscriber_id
JOIN libraries AS l
    ON s.subscriber_id = l.subscriber_id
WHERE s.subscriber_id = :reg_subscriber_id;

SELECT
    (SELECT COUNT(*) FROM subscribers) AS subscribers,
    (SELECT COUNT(*) FROM profiles) AS profiles,
    (SELECT COUNT(*) FROM libraries) AS libraries;


-- Limpieza exclusiva del registro de prueba.
-- Se realiza despues de comprobar el COMMIT.
-- No se eliminan registros originales de Laura.
\echo 'C1: Limpieza de los registros de prueba'

BEGIN;

DELETE FROM profiles
WHERE subscriber_id = :reg_subscriber_id;

DELETE FROM libraries
WHERE subscriber_id = :reg_subscriber_id;

DELETE FROM subscribers
WHERE subscriber_id = :reg_subscriber_id;

COMMIT;


-- ------------------------------------------------------------
-- C2. Registro fallido de un suscriptor
-- Regla: un fallo intermedio debe revertir toda la operacion.
-- ------------------------------------------------------------

\echo ''
\echo 'C2: Registro fallido de un suscriptor'

-- Estado anterior a la transaccion fallida.
SELECT
    (SELECT COUNT(*) FROM subscribers) AS subscribers,
    (SELECT COUNT(*) FROM profiles) AS profiles,
    (SELECT COUNT(*) FROM libraries) AS libraries;


BEGIN;

-- 1. Registrar al suscriptor.
INSERT INTO subscribers (
    subscriber_email,
    registered_at,
    subscription_name
)
VALUES (
    'yo_merengues@mail.com',
    CURRENT_DATE,
    'Premium'
)
RETURNING subscriber_id
\gset fallo_

-- 2. Crear su perfil.
INSERT INTO profiles (
    subscriber_id,
    display_name,
    photo_path,
    country_code
)
VALUES (
    :fallo_subscriber_id,
    'yo_merengues',
    NULL,
    'MX'
);

-- Comprobar que ambas inserciones ocurrieron
-- dentro de la transaccion, antes del fallo.
SELECT
    s.subscriber_email,
    p.display_name
FROM subscribers AS s
JOIN profiles AS p
    ON s.subscriber_id = p.subscriber_id
WHERE s.subscriber_id = :fallo_subscriber_id;


-- 3. Intentar crear una biblioteca con ID duplicado.
-- L001 ya pertenece a Ana.
-- Se permite continuar en psql para ejecutar ROLLBACK.

\set ON_ERROR_STOP off

INSERT INTO libraries (
    library_id,
    subscriber_id
)
VALUES (
    'L001',
    :fallo_subscriber_id
);

-- Conservar el codigo del error antes del ROLLBACK.
\set error_registro :SQLSTATE
\set ON_ERROR_STOP on

ROLLBACK;


-- Comprobar que se produjo el error esperado.
SELECT :'error_registro' = '23505' AS error_esperado
\gset

\if :error_esperado
    \echo 'PASS C2: Violacion de PRIMARY KEY detectada.'
    \echo 'SQLSTATE:' :error_registro
\else
    DO $$
    BEGIN
        RAISE EXCEPTION 'FALLO C2: Error distinto al esperado.';
    END;
    $$;
\endif


-- Verificar que el suscriptor y su perfil desaparecieron.
\echo 'C2: Verificacion posterior al ROLLBACK'

SELECT
    (SELECT COUNT(*)
     FROM subscribers
     WHERE subscriber_id = :fallo_subscriber_id)
        AS subscriber_insertado,

    (SELECT COUNT(*)
     FROM profiles
     WHERE subscriber_id = :fallo_subscriber_id)
        AS profile_insertado,

    (SELECT COUNT(*)
     FROM libraries
     WHERE subscriber_id = :fallo_subscriber_id)
        AS library_insertada;


-- Verificar que la biblioteca original permanece intacta.
SELECT
    l.library_id,
    s.subscriber_email
FROM libraries AS l
JOIN subscribers AS s
    ON l.subscriber_id = s.subscriber_id
WHERE l.library_id = 'L001';


-- Verificar el estado final de las tres tablas.
SELECT
    (SELECT COUNT(*) FROM subscribers) AS subscribers,
    (SELECT COUNT(*) FROM profiles) AS profiles,
    (SELECT COUNT(*) FROM libraries) AS libraries;


-- ============================================================
-- FIN DE LAS PRUEBAS DE REGISTRO
-- ============================================================


-- ============================================================
-- PREPARACION DE LAS PRUEBAS DE ELIMINACION
-- ============================================================

\echo ''
\echo 'Preparacion: Suscriptor temporal para pruebas de eliminacion'

-- Inventario inicial del catalogo musical.
SELECT
    (SELECT COUNT(*) FROM songs) AS songs,
    (SELECT COUNT(*) FROM albums) AS albums,
    (SELECT COUNT(*) FROM artists) AS artists;


BEGIN;

-- 1. Crear al suscriptor de prueba.
INSERT INTO subscribers (
    subscriber_email,
    registered_at,
    subscription_name
)
VALUES (
    'eliminacion_prueba@example.test',
    CURRENT_DATE,
    'Premium'
)
RETURNING subscriber_id
\gset elim_


-- 2. Crear su perfil.
INSERT INTO profiles (
    subscriber_id,
    display_name,
    photo_path,
    country_code
)
VALUES (
    :elim_subscriber_id,
    'usuario_eliminacion',
    NULL,
    'MX'
);


-- 3. Crear su biblioteca.
INSERT INTO libraries (
    library_id,
    subscriber_id
)
VALUES (
    'LDEL01',
    :elim_subscriber_id
);


-- 4. Crear su playlist.
INSERT INTO playlists (
    playlist_id,
    name,
    created_at,
    subscriber_id
)
VALUES (
    9001,
    'Playlist eliminacion',
    CURRENT_DATE,
    :elim_subscriber_id
);


-- 5. Agregar canciones a su playlist.
INSERT INTO playlist_song (
    playlist_id, song_id, position, added_at
)
VALUES
    (9001, 101, 1, CURRENT_DATE),
    (9001, 104, 2, CURRENT_DATE);


-- 6. Guardar canciones en su biblioteca.
INSERT INTO library_song (
    library_id, song_id
)
VALUES
    ('LDEL01', 102),
    ('LDEL01', 104);


-- 7. Guardar un album en su biblioteca.
INSERT INTO library_album (
    library_id, album_id
)
VALUES
    ('LDEL01', 205);

COMMIT;


-- Vista temporal para consultar los registros
-- pertenecientes exclusivamente al suscriptor de prueba.
CREATE TEMP VIEW estado_eliminacion AS

SELECT 'subscribers' AS tabla, COUNT(*) AS registros
FROM subscribers
WHERE subscriber_id = :elim_subscriber_id

UNION ALL

SELECT 'profiles', COUNT(*)
FROM profiles
WHERE subscriber_id = :elim_subscriber_id

UNION ALL

SELECT 'libraries', COUNT(*)
FROM libraries
WHERE subscriber_id = :elim_subscriber_id

UNION ALL

SELECT 'playlists', COUNT(*)
FROM playlists
WHERE subscriber_id = :elim_subscriber_id

UNION ALL

SELECT 'playlist_song', COUNT(*)
FROM playlist_song
WHERE playlist_id = 9001

UNION ALL

SELECT 'library_song', COUNT(*)
FROM library_song
WHERE library_id = 'LDEL01'

UNION ALL

SELECT 'library_album', COUNT(*)
FROM library_album
WHERE library_id = 'LDEL01';


\echo 'Estado inicial del suscriptor de prueba'

SELECT *
FROM estado_eliminacion
ORDER BY tabla;

SELECT *
FROM playlist_song
WHERE playlist_id = 9001
ORDER BY position;

SELECT *
FROM library_song
WHERE library_id = 'LDEL01'
ORDER BY song_id;

-- ------------------------------------------------------------
-- C3. Eliminacion fallida de un suscriptor
-- Regla: un fallo intermedio debe revertir toda la eliminacion.
-- ------------------------------------------------------------

\echo ''
\echo 'C3: Eliminacion fallida de un suscriptor'

BEGIN;


-- 1. Eliminar las canciones de sus playlists.
DELETE FROM playlist_song
WHERE playlist_id IN (
    SELECT playlist_id
    FROM playlists
    WHERE subscriber_id = :elim_subscriber_id
);


-- 2. Eliminar las canciones guardadas en su biblioteca.
DELETE FROM library_song
WHERE library_id IN (
    SELECT library_id
    FROM libraries
    WHERE subscriber_id = :elim_subscriber_id
);


-- Verificar que las asociaciones fueron eliminadas
-- dentro de la transaccion.
\echo 'C3: Estado intermedio antes del error'

SELECT *
FROM estado_eliminacion
ORDER BY tabla;


-- 3. Intentar eliminar al suscriptor prematuramente.
-- Todavia existen su perfil, biblioteca y playlist.
-- PostgreSQL debe rechazar esta operacion.

\set ON_ERROR_STOP off

DELETE FROM subscribers
WHERE subscriber_id = :elim_subscriber_id;

\set error_eliminacion :SQLSTATE
\set ON_ERROR_STOP on

ROLLBACK;


-- Verificar que se produjo el error esperado.
SELECT :'error_eliminacion' = '23503' AS error_esperado
\gset

\if :error_esperado
    \echo 'PASS C3: Violacion de FOREIGN KEY detectada.'
    \echo 'SQLSTATE:' :error_eliminacion
\else
    DO $$
    BEGIN
        RAISE EXCEPTION 'FALLO C3: Error distinto al esperado.';
    END;
    $$;
\endif


-- Verificar que todos los registros fueron recuperados.
\echo 'C3: Verificacion posterior al ROLLBACK'

SELECT *
FROM estado_eliminacion
ORDER BY tabla;


-- Verificar el contenido de las asociaciones recuperadas.
SELECT *
FROM playlist_song
WHERE playlist_id = 9001
ORDER BY position;

SELECT *
FROM library_song
WHERE library_id = 'LDEL01'
ORDER BY song_id;


-- Verificar el total de registros del suscriptor de prueba.
SELECT
    SUM(registros) AS registros_recuperados
FROM estado_eliminacion;

-- ------------------------------------------------------------
-- C4. Eliminacion exitosa de un suscriptor
-- Regla: eliminar al suscriptor y todas sus dependencias,
-- conservando el catalogo musical.
-- No se utiliza ON DELETE CASCADE.
-- ------------------------------------------------------------

\echo ''
\echo 'C4: Eliminacion exitosa de un suscriptor'

BEGIN;


-- 1. Eliminar canciones asociadas a sus playlists.
DELETE FROM playlist_song
WHERE playlist_id IN (
    SELECT playlist_id
    FROM playlists
    WHERE subscriber_id = :elim_subscriber_id
);


-- 2. Eliminar canciones guardadas en su biblioteca.
DELETE FROM library_song
WHERE library_id IN (
    SELECT library_id
    FROM libraries
    WHERE subscriber_id = :elim_subscriber_id
);


-- 3. Eliminar albumes guardados en su biblioteca.
DELETE FROM library_album
WHERE library_id IN (
    SELECT library_id
    FROM libraries
    WHERE subscriber_id = :elim_subscriber_id
);


-- 4. Eliminar sus playlists.
DELETE FROM playlists
WHERE subscriber_id = :elim_subscriber_id;


-- 5. Eliminar su biblioteca.
DELETE FROM libraries
WHERE subscriber_id = :elim_subscriber_id;


-- 6. Eliminar su perfil.
DELETE FROM profiles
WHERE subscriber_id = :elim_subscriber_id;


-- Eliminar el historial personal del suscriptor.
DELETE FROM subscriber_song_play
WHERE subscriber_id = :elim_subscriber_id;


-- 7. Eliminar finalmente al suscriptor.
DELETE FROM subscribers
WHERE subscriber_id = :elim_subscriber_id;


COMMIT;


-- Verificar que no permanecen registros de prueba.
\echo 'C4: Verificacion posterior al COMMIT'

SELECT *
FROM estado_eliminacion
ORDER BY tabla;


SELECT
    SUM(registros) AS registros_restantes
FROM estado_eliminacion;


-- Comprobacion automatica de la eliminacion.
SELECT SUM(registros) = 0 AS eliminacion_correcta
FROM estado_eliminacion
\gset

\if :eliminacion_correcta
    \echo 'PASS C4: Suscriptor y dependencias eliminados.'
\else
    DO $$
    BEGIN
        RAISE EXCEPTION 'FALLO C4: Existen registros de prueba.';
    END;
    $$;
\endif


-- ==========================================================
-- C5. Eliminacion de un suscriptor con reproducciones
-- ==========================================================

\echo 'C5. Eliminacion con historial de reproducciones'

BEGIN;

DO $$
DECLARE

    v_subscriber_id INTEGER;
    v_song_id INTEGER;
    v_play_date DATE;

    v_daily_before BIGINT;
    v_daily_after BIGINT;

BEGIN

    -- Seleccionar una cancion existente.
    SELECT song_id
    INTO STRICT v_song_id
    FROM songs
    ORDER BY song_id
    LIMIT 1;

    -- Seleccionar un dia de la semana anterior.
    v_play_date := DATE_TRUNC(
        'week',
        CURRENT_TIMESTAMP AT TIME ZONE 'UTC'
    )::DATE - 7;

    -- Crear un suscriptor temporal.
    INSERT INTO subscribers (
        subscriber_email,
        registered_at,
        subscription_name
    )
    SELECT
        FORMAT(
            'test-t4-%s@example.invalid',
            PG_BACKEND_PID()
        ),
        CURRENT_DATE,
        subscription_name
    FROM subscriptions
    ORDER BY subscription_name
    LIMIT 1
    RETURNING subscriber_id
    INTO v_subscriber_id;

    -- Simular tres reproducciones del suscriptor.
    INSERT INTO subscriber_song_play (
        subscriber_id,
        song_id,
        num_rep
    )
    VALUES (
        v_subscriber_id,
        v_song_id,
        3
    );

    -- Agregar sus tres reproducciones al historial diario.
    INSERT INTO song_daily_play (
        song_id,
        play_date,
        num_rep
    )
    VALUES (
        v_song_id,
        v_play_date,
        3
    )
    ON CONFLICT (song_id, play_date)
    DO UPDATE SET
        num_rep = song_daily_play.num_rep
                  + EXCLUDED.num_rep;

    SELECT num_rep
    INTO STRICT v_daily_before
    FROM song_daily_play
    WHERE song_id = v_song_id
      AND play_date = v_play_date;


    -- ------------------------------------------------------
    -- C5.1. Intento de eliminacion directa.
    -- ------------------------------------------------------

    BEGIN

        DELETE FROM subscribers
        WHERE subscriber_id = v_subscriber_id;

        RAISE EXCEPTION
            'FAIL C5.1: La FK no impidio la eliminacion';

    EXCEPTION
        WHEN foreign_key_violation THEN

            RAISE NOTICE
                'PASS C5.1: La FK protege al suscriptor';

    END;


    -- ------------------------------------------------------
    -- C5.2. Eliminacion en el orden correcto.
    -- ------------------------------------------------------

    DELETE FROM subscriber_song_play
    WHERE subscriber_id = v_subscriber_id;

    DELETE FROM subscribers
    WHERE subscriber_id = v_subscriber_id;

    IF EXISTS (
        SELECT 1
        FROM subscribers
        WHERE subscriber_id = v_subscriber_id
    ) OR EXISTS (
        SELECT 1
        FROM subscriber_song_play
        WHERE subscriber_id = v_subscriber_id
    ) THEN

        RAISE EXCEPTION
            'FAIL C5.2: Eliminacion incompleta';

    END IF;

    RAISE NOTICE
        'PASS C5.2: Suscriptor e historial eliminados';


    -- ------------------------------------------------------
    -- C5.3. Conservacion del historial global.
    -- ------------------------------------------------------

    SELECT num_rep
    INTO STRICT v_daily_after
    FROM song_daily_play
    WHERE song_id = v_song_id
      AND play_date = v_play_date;

    IF v_daily_after IS DISTINCT FROM v_daily_before THEN

        RAISE EXCEPTION
            'FAIL C5.3: El conteo diario fue alterado';

    END IF;

    RAISE NOTICE
        'PASS C5.3: Historial global conservado';

    RAISE NOTICE
        'PASS C5: Todas las validaciones aprobadas';

END $$;

-- Revertir todos los datos sinteticos de esta prueba.
ROLLBACK;


-- ============================================================
-- VERIFICACION FINAL DE LOS DATOS ORIGINALES
-- ============================================================

\echo ''
\echo 'Verificacion final del catalogo musical'

SELECT
    (SELECT COUNT(*) FROM songs) AS songs,
    (SELECT COUNT(*) FROM albums) AS albums,
    (SELECT COUNT(*) FROM artists) AS artists;


\echo 'Verificacion de los suscriptores originales'

SELECT
    s.subscriber_id,
    s.subscriber_email,
    p.display_name,
    l.library_id
FROM subscribers AS s
JOIN profiles AS p
    ON s.subscriber_id = p.subscriber_id
JOIN libraries AS l
    ON s.subscriber_id = l.subscriber_id
ORDER BY s.subscriber_id;


\echo 'Inventario final de registros'

SELECT
    (SELECT COUNT(*) FROM countries) AS countries,
    (SELECT COUNT(*) FROM subscriptions) AS subscriptions,
    (SELECT COUNT(*) FROM songs) AS songs,
    (SELECT COUNT(*) FROM artists) AS artists,
    (SELECT COUNT(*) FROM subscribers) AS subscribers,
    (SELECT COUNT(*) FROM albums) AS albums,
    (SELECT COUNT(*) FROM profiles) AS profiles,
    (SELECT COUNT(*) FROM libraries) AS libraries,
    (SELECT COUNT(*) FROM playlists) AS playlists,
    (SELECT COUNT(*) FROM song_artist) AS song_artist,
    (SELECT COUNT(*) FROM song_album) AS song_album,
    (SELECT COUNT(*) FROM playlist_song) AS playlist_song,
    (SELECT COUNT(*) FROM library_song) AS library_song,
    (SELECT COUNT(*) FROM library_album) AS library_album
\gset final_

SELECT
    :final_countries +
    :final_subscriptions +
    :final_songs +
    :final_artists +
    :final_subscribers +
    :final_albums +
    :final_profiles +
    :final_libraries +
    :final_playlists +
    :final_song_artist +
    :final_song_album +
    :final_playlist_song +
    :final_library_song +
    :final_library_album AS total_registros;


DROP VIEW estado_eliminacion;


-- ============================================================
-- FIN DE LA SECCION C
-- ============================================================
