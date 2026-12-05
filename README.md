# Spotify — Base de datos relacional y pipeline de reproducciones

**Maestría en Ciencia de Datos**
**Asignatura:** Ingeniería de Datos
**Proyecto integrador:** Tarea 3 — Base de datos relacional · Tarea 4 — Reproducciones con Kafka

## Contenido

- [Contexto y objetivos](#1-contexto-y-objetivos)
- [Arquitectura y tecnologías](#2-arquitectura-y-tecnologías)
- [Estructura del repositorio](#3-estructura-del-repositorio)
- [Modelo de datos](#4-modelo-de-datos)
- [Contrato de eventos y reglas de negocio](#5-contrato-de-eventos-y-reglas-de-negocio)
- [Decisiones de implementación](#6-decisiones-de-implementación)
- [Instalación y ejecución](#7-instalación-y-ejecución)
- [Consultas y pruebas SQL](#8-consultas-y-pruebas-sql)
- [Verificación y certificación integral](#9-verificación-y-certificación-integral)
- [Limitaciones](#10-limitaciones-y-consideraciones-de-producción)
- [Referencias](#11-referencias)

## 1. Contexto y objetivos

Ejercicio académico inspirado en Spotify; no representa su arquitectura interna real. Amplía el modelo relacional de las tareas anteriores para recibir eventos musicales, conservarlos en crudo y mantener conteos de reproducciones válidas. Permite responder las preguntas originales de Laura y calcular la canción más escuchada históricamente, el top 100 de la última semana completa y el top 20 histórico de un suscriptor.

El proyecto sigue una evolución continua: modelado conceptual (Tarea 1), normalización hasta tercera forma normal (Tarea 2), implementación y pruebas relacionales (Tarea 3), y generación, ingesta, transformación y reconciliación de eventos (Tarea 4).

**Dos rutas de aprendizaje:** para ejecutar el sistema terminado, seguir la sección 7 y luego las secciones 9 y 10; para reconstruirlo progresivamente y comprender cómo se implementó, seguir la sección 8 en una carpeta de laboratorio separada.

## 2. Arquitectura y tecnologías

```mermaid
flowchart LR
    PG[(PostgreSQL 18)] -->|Catálogo| P[Producer]
    P -->|JSON| K[Kafka 4.1.0: streams]
    K --> C[Consumer]
    C --> R[(Crudo: streams.log)]
    R --> X[Processor]
    CR[Cron: cada 5 min] --> X
    X <-->|Checkpoint, identidades y lote pendiente| S[(SQLite)]
    X -->|Transacción de conteos| PG
    P --> L[(sent.log)]
    L --> V[Verify]
    PG -->|Solo lectura| V
```

| Tecnología | Responsabilidad |
|---|---|
| PostgreSQL 18 | Catálogo, suscriptores y conteos agregados |
| Apache Kafka 4.1.0 | Broker KRaft de un nodo, tópico `streams` con una partición |
| Python 3.13 | Generación, ingesta, transformación y verificación |
| confluent-kafka / psycopg 3 | Clientes de Kafka y PostgreSQL |
| SQLite / sqlite3 | Estado técnico persistente fuera de PostgreSQL |
| uv | Dependencias bloqueadas en `uv.lock` |
| cron | Procesamiento periódico |
| Docker / Compose | Infraestructura declarativa y volúmenes |
| SQL / psql / PL/pgSQL | Consultas, restricciones y pruebas transaccionales |
| Bash / Git / Mermaid | Automatización, control de versiones y diagramas |

El entorno de desarrollo fue Ubuntu sobre WSL2, Windows y VS Code. Los cinco servicios son `postgres`, `kafka`, `producer`, `consumer` y `processor`. Los tres programas de ingesta/simulación utilizan un Dockerfile común; el servicio processor mantiene cron en primer plano. El simulador se separa de `ingestion/` porque representa una aplicación externa al sistema de ingesta.

## 3. Estructura del repositorio

```text
bd-spotify/
├── app_simulator/
│   └── producer.py
├── ingestion/
│   ├── consumer.py
│   ├── processor.py
│   ├── verify.py
│   └── crontab
├── db/
│   ├── 01_schema.sql
│   ├── 02_seed.sql
│   └── 03_play_counts.sql
├── docs/
│   ├── diagrama_conceptual.mmd
│   ├── diagrama_conceptual.png
│   ├── diagrama_er.mmd
│   └── diagrama_er.png
├── .dockerignore
├── .env.example
├── .gitignore
├── .python-version
├── Dockerfile
├── docker-compose.yml
├── pyproject.toml
├── uv.lock
├── tests.sql
└── README.md
```

## 4. Modelo de datos

### 4.1. Diagrama conceptual original

![Diagrama conceptual de Spotify](docs/diagrama_conceptual.png)

### 4.2. Diagrama entidad-relación actualizado

![Diagrama ER de Spotify](docs/diagrama_er.png)

El modelo conceptual original se conserva como antecedente. El diagrama ER actualizado incorpora las dos tablas agregadas. Los archivos Mermaid permiten editar y versionar ambos diagramas.

| Elemento | Tarea 3 | Tarea 4 |
|---|---:|---:|
| Tablas | 14 | 16 |
| Atributos | 45 | 51 |
| Llaves primarias | 14 | 16 |
| Llaves foráneas | 17 | 20 |
| UNIQUE | 4 | 4 |
| CHECK explícitas | 4 | 6 |
| Registros iniciales | 89 | 89 |

Las 14 tablas originales mantienen el modelo normalizado: suscriptores, perfiles, bibliotecas, playlists, canciones, artistas, álbumes, planes, países y tablas asociativas. `subscriber_id` es un entero generado por identidad; `subscriber_email` conserva su restricción UNIQUE. Los 89 registros originales incluyen 8 canciones, 4 suscriptores, 11 artistas, 6 álbumes, 4 planes y los demás registros de catálogo y asociaciones.

### 4.3. Tablas nuevas (`db/03_play_counts.sql`)

| Tabla | Grano | PK | FK | Conteo |
|---|---|---|---|---|
| `subscriber_song_play` | Suscriptor y canción, histórico | `(subscriber_id, song_id)` | `subscribers`, `songs` | `num_rep BIGINT` |
| `song_daily_play` | Canción y día UTC | `(song_id, play_date)` | `songs` | `num_rep BIGINT` |

Todos los campos nuevos son NOT NULL; ambos conteos tienen CHECK `num_rep > 0`. `play_date` es DATE y los IDs son INTEGER. Cada padre puede tener cero o muchas filas de conteos. No se guardan eventos individuales en PostgreSQL ni se usa ON DELETE CASCADE. Se conservan `01_schema.sql` y `02_seed.sql` sin modificaciones.

### 4.4. Decisiones del modelo relacional original

- Se utiliza `subscriber_id INTEGER GENERATED BY DEFAULT AS IDENTITY` como llave primaria; el correo permanece obligatorio y único. La carga obtiene los IDs por correo, sin depender de números de identidad preasignados.
- Las relaciones N:M se resuelven con tablas asociativas y llaves primarias compuestas; los países se centralizan en `countries`.
- La duración musical se almacena en segundos enteros positivos (por ejemplo, 3:17 equivale a 197 segundos). Los precios no pueden ser negativos; las posiciones y los números de pista son positivos y únicos dentro de su playlist o álbum.
- Cada suscriptor pertenece a un plan. Perfil y biblioteca son obligatorios según el negocio, aunque el esquema garantiza como máximo uno de cada uno. Puede haber playlists y bibliotecas vacías; los nombres de playlists pueden repetirse. La fotografía del perfil es opcional; las imágenes se representan por rutas.
- Cada álbum pertenece a un artista; una canción puede aparecer en varios álbumes o en ninguno. La existencia de al menos un artista por canción y una canción por álbum es una regla de negocio, no una garantía de las FK por sí solas. No se modela el historial de precios de los planes.

### 4.5. Orden de dependencias y datos iniciales

`01_schema.sql` crea las tablas en orden de dependencia; `02_seed.sql` carga los registros derivados de las cuatro exportaciones de Laura. `03_play_counts.sql` se ejecuta después y crea las tablas de conteos vacías.

| Nivel | Tablas | Registros iniciales por tabla |
|---|---|---|
| 1 | `countries`, `subscriptions`, `songs` | 5, 4, 8 |
| 2 | `artists`, `subscribers` | 11, 4 |
| 3 | `albums`, `profiles`, `libraries`, `playlists` | 6, 4, 4, 5 |
| 4 | `song_artist`, `song_album`, `playlist_song`, `library_song`, `library_album` | 12, 8, 10, 5, 3 |
| Migración | `subscriber_song_play`, `song_daily_play` | 0, 0 |
| **Total** | **16 tablas** | **89 registros** |

Se mantienen los IDs originales de canciones, artistas, álbumes y playlists. Los casos de prueba del catálogo incluyen el plan Estudiantil sin suscriptores (precio ficticio de $69 MXN), el artista A11 — Adrian Trujillo sin canciones ni álbumes, la playlist 13 — Viaje vacía, la canción 108 — Calor de Agosto sin álbum y la biblioteca L003 de Marta vacía. Los registros temporales de `tests.sql` no forman parte de la carga inicial.

## 5. Contrato de eventos y reglas de negocio

Ejemplo de mensaje JSON (ilustrativo):

```json
{"event_id":"d38727d2-6312-4510-8b5d-5f7f73c115e0","subscriber_id":1,"song_id":101,"played_at":"2026-12-01T23:50:00-07:00","ms_played":30000}
```

| Campo | Tipo y significado |
|---|---|
| `event_id` | Identificador UUID del evento original; un duplicado conserva el mismo ID y contenido |
| `subscriber_id` | Entero; suscriptor existente |
| `song_id` | Entero; canción existente |
| `played_at` | Fecha y hora ISO 8601 con zona horaria |
| `ms_played` | Entero; milisegundos reproducidos |

- Una reproducción válida dura al menos 30 000 ms; una duración menor es un skip.
- Los duplicados intencionales se programan con un retraso aleatorio de hasta 300 segundos desde el envío original. La regla de negocio mide ese retraso por llegada a Kafka, no por `played_at`.
- `played_at` representa cuándo ocurrió la reproducción; puede ser anterior a su llegada por el modo sin conexión. Se convierte a UTC antes de obtener `play_date`.
- El ranking semanal cubre el intervalo desde el lunes anterior (inclusive) hasta el lunes actual (exclusive), según UTC. El histórico personal no tiene ventana temporal.
- Los rankings se ordenan por conteo descendente y `song_id` ascendente para resolver empates. Solo muestran canciones con reproducciones en el ámbito consultado.

## 6. Decisiones de implementación

### 6.1. Producer

Consulta los IDs existentes y la duración de las canciones al iniciar. Genera eventos originales con UUID, skips y reproducciones ocurridas en fechas aleatorias de los últimos `MAX_PLAY_AGE_DAYS` días. Publica en Kafka y escribe únicamente los originales confirmados en `/app/logs/sent.log`. Una cola de prioridad programa duplicados idénticos sin bloquear intencionalmente el intervalo de generación. `--max-events` permite pruebas finitas. Atiende SIGINT y SIGTERM; los duplicados todavía pendientes en memoria pueden descartarse al detenerse.

### 6.2. Consumer y almacenamiento crudo

El consumidor pertenece al grupo `ingestion`. Lee desde el primer offset disponible cuando no hay uno confirmado, conserva los mensajes como bytes y agrega un salto de línea. No interpreta, filtra ni deduplica. El crudo es un archivo acumulativo por tópico (`/app/data/raw/streams.log`): facilita auditoría, lectura incremental y reprocesamiento. No se rota en este ejercicio. Antes de confirmar manualmente el offset, escribe, hace flush y fsync. Un fallo entre la escritura y la confirmación puede ocasionar una nueva entrega (at-least-once). Un bloqueo limita los escritores simultáneos y se recupera una escritura final incompleta al iniciar.

### 6.3. Processor y recuperación

Cron ejecuta `ingestion/processor.py` cada cinco minutos (`*/5 * * * *`). El processor lee solo las líneas completas posteriores al checkpoint, valida el evento, deduplica por `event_id`, descarta skips y referencias inexistentes, convierte la fecha a UTC y agrega los conteos por las dos llaves compuestas.

El archivo `/app/data/state/streams.sqlite3` conserva `seen_events` y `progress` (posición en bytes, inodo y lote pendiente). Se guardan las identidades vistas durante toda la ejecución, sin expiración. Esto evita duplicados entre lotes y también los causados por una entrega posterior a un reinicio del consumidor. No se usa `played_at` para decidir cuándo expira una identidad. Un archivo de bloqueo impide corridas simultáneas para el mismo tópico.

Protocolo de recuperación:

1. Registrar en una transacción SQLite las identidades, el checkpoint y los valores absolutos objetivo del lote.
2. Aplicar ambas tablas de conteos dentro de una transacción PostgreSQL con `INSERT ... ON CONFLICT DO UPDATE`.
3. Marcar el lote como finalizado en SQLite.

Al reiniciar, se recupera primero un lote pendiente. Reaplicar sus valores absolutos no incrementa dos veces el conteo. Se supone un único escritor de conteos durante la ingesta y la conservación coordinada de PostgreSQL y del estado local. Las pruebas de fallo antes y después del COMMIT verifican rollback y recuperación idempotente.

### 6.4. Volúmenes y monitoreo

| Volumen | Uso |
|---|---|
| `datos` | Datos persistentes de PostgreSQL |
| `crudo` | `/app/data/raw/` y `/app/data/state/` |
| `logs` | `/app/logs/` |

`producer.log`, `consumer.log` y `processor.log` registran actividad y errores. `processor-cron.log` captura las salidas del proceso lanzado por cron. `sent.log` es la referencia de los originales, no un log de monitoreo. El servicio processor copia las variables necesarias a `/etc/environment` con permisos 600 antes de ejecutar `exec cron -f`.

## 7. Instalación y ejecución

### 7.1. Requisitos previos

Requisitos: Git, Docker con Compose v2 y una terminal Bash (WSL2 en Windows). En Windows, iniciar Docker Desktop con la integración WSL habilitada. No se requiere instalar PostgreSQL, Kafka ni Python en el anfitrión para ejecutar el proyecto; uv local es útil para desarrollo.

```bash
git --version
docker --version
docker compose version
docker info --format '{{.ServerVersion}}'
```

El puerto 5432 del anfitrión debe estar libre. Si otro proyecto de práctica lo utiliza, detenerlo sin borrar sus volúmenes. Los servicios internos se comunican por DNS de Compose (`postgres`, `kafka`), no por `localhost`.

### 7.2. Obtener y configurar el proyecto terminado

```bash
git clone https://github.com/MikeAGuerrero/bd-spotify.git
cd bd-spotify
cp .env.example .env
chmod 600 .env
```

Editar `.env` antes de iniciar. Establecer una contraseña local propia; no publicar el archivo. Los comandos siguientes suponen el usuario `admin` y la base `spotify`.

| Variable | Valor de ejemplo | Descripción |
|---|---|---|
| `POSTGRES_USER` | `admin` | Usuario de PostgreSQL |
| `POSTGRES_PASSWORD` | Elegir contraseña local | Contraseña de PostgreSQL |
| `POSTGRES_DB` | `spotify` | Base de datos |
| `KAFKA_TOPIC` | `streams` | Tópico de eventos |
| `INTERVAL_SECONDS` | `2` | Intervalo de generación de originales |
| `SKIP_RATE` | `0.20` | Probabilidad de skip |
| `DUPLICATE_RATE` | `0.15` | Probabilidad de programar un duplicado |
| `MAX_DUPLICATE_DELAY_SECONDS` | `300` | Retraso máximo programado, en segundos |
| `MAX_PLAY_AGE_DAYS` | `14` | Antigüedad máxima de `played_at` |

Compose proporciona internamente `POSTGRES_HOST=postgres`, `KAFKA_BOOTSTRAP_SERVERS=kafka:9092` y `KAFKA_GROUP_ID=ingestion` a los servicios correspondientes. `LOG_DIR` es una opción técnica para aislar logs de prueba.

### 7.3. Construir e iniciar

Para una instalación nueva, ejecutar lo siguiente. Si se está actualizando una instalación previa de la Tarea 3 con un volumen existente, aplicar **primero** la migración indicada más abajo.

```bash
docker compose config --quiet
docker compose up -d --build
docker compose ps
```

Verificar la base de datos:

```bash
docker compose exec postgres pg_isready -U admin -d spotify
docker compose exec postgres psql -U admin -d spotify -c '\dt'
```

Se esperan 16 tablas y cinco servicios activos. En la primera ejecución pueden aparecer reinicios transitorios mientras se inicializan las dependencias. Revisar los logs si no se recuperan.

En un volumen vacío PostgreSQL ejecuta automáticamente `01_schema.sql`, `02_seed.sql` y `03_play_counts.sql`. Si se actualiza una instalación de la Tarea 3 con datos existentes, detener los servicios de ingesta si estuvieran activos, aplicar la migración una vez y después ejecutar el arranque completo:

```bash
docker compose stop producer consumer processor
docker compose up -d postgres
# Continuar cuando PostgreSQL acepte conexiones.
docker compose exec postgres psql -X -U admin -d spotify \
    -v ON_ERROR_STOP=1 -f /docker-entrypoint-initdb.d/03_play_counts.sql
docker compose up -d --build
```

La migración es idempotente respecto a una estructura compatible. No modificar migraciones ya aplicadas; un cambio posterior requiere otra migración.

### 7.4. Monitoreo

```bash
docker compose logs --tail 5 producer
docker compose logs --tail 5 consumer
docker compose exec processor crontab -l
docker compose exec processor tail -n 20 /app/logs/processor.log
docker compose exec processor wc -l /app/data/raw/streams.log
docker compose exec kafka /opt/kafka/bin/kafka-consumer-groups.sh \
    --bootstrap-server kafka:9092 --describe --group ingestion
```

El lag mide offsets pendientes de confirmar por el consumidor; no demuestra que el processor haya actualizado PostgreSQL. Cron se ejecuta en los minutos múltiplos de cinco. Los errores transitorios de arranque pueden resolverse mediante el reinicio de los servicios correspondientes; `depends_on` por sí solo no garantiza disponibilidad.

### 7.5. Detención y reinicio desde cero

```bash
docker compose stop producer processor
# Detener el proyecto, conservando los volúmenes nombrados:
docker compose down
```

Kafka no tiene un volumen nombrado en este diseño; no se debe asumir que sus mensajes y offsets sobreviven a `down` seguido de `up`. Para pausar y reanudar conservando los contenedores, preferir `stop` y `start`. **ADVERTENCIA:** `docker compose down -v` elimina los volúmenes de práctica (base, crudo, estado y logs). Usarlo exclusivamente para una reconstrucción intencional de los datos de prueba.


## 8. Consultas y pruebas SQL

Con el productor detenido, la ingesta drenada y el processor detenido, ejecutar:

```bash
docker compose exec postgres psql -X -U admin -d spotify \
    -v ON_ERROR_STOP=1 -f /tests.sql
```

Seleccionar otro suscriptor para el ranking personal:

```bash
docker compose exec postgres psql -X -U admin -d spotify \
    -v ON_ERROR_STOP=1 -v top_subscriber_id=2 -f /tests.sql
```

| Sección | Propósito |
|---|---|
| A1–A4 | Playlist 10: 3 canciones con artistas; planes: Familiar 2, Gratuita 1, Premium 1, Estudiantil 0; canción sin álbum: Calor de Agosto; bibliotecas: 4 suscriptores |
| A5 | Canción más escuchada históricamente a partir de `song_daily_play` |
| A6 | Top 100 de la última semana completa en UTC |
| A7 | Top 20 histórico por suscriptor, parametrizable |
| B1–B8 | Pruebas de restricciones e integridad referencial |
| C1–C4 | Registro y eliminación transaccional, con casos de COMMIT y ROLLBACK |
| C5 | Protección referencial y conservación del historial global; datos sintéticos revertidos |

Las pruebas B comprueban los códigos SQLSTATE esperados: B1 y B6 (PK simple y compuesta) = `23505`; B2 y B8 (FK e intento de DELETE) = `23503`; B3 y B7 (UNIQUE simple y compuesta) = `23505`; B4 (NOT NULL) = `23502`; B5 (CHECK) = `23514`. C1 prueba el registro con COMMIT; C2 su ROLLBACK; C3 la eliminación fallida y reversión; C4 la eliminación exitosa con COMMIT. C5 prueba las nuevas dependencias en una transacción revertida.

C2 y C3 incluyen errores intencionales. La ejecución correcta del archivo termina con código 0. C4 elimina explícitamente las dependencias, incluido `subscriber_song_play`, antes del suscriptor. Los datos de pruebas no deben quedar en las tablas. Las secuencias pueden avanzar aunque se revierta una transacción.

**Conservación histórica:** eliminar un suscriptor no modifica `song_daily_play` y por tanto no cambia el top semanal. El historial personal de esa cuenta desaparece. Después de una eliminación permanente de una cuenta con reproducciones, las dos tablas ya no tienen necesariamente los mismos totales. La reconciliación de este ejercicio se realiza sin eliminaciones permanentes de cuentas con reproducciones; C5 revierte sus datos de prueba.

## 9. Verificación y certificación integral

### 9.1. Procedimiento

En un entorno de práctica que pueda eliminarse, comprobar primero la carpeta y el proyecto Compose. La siguiente secuencia destruye los datos de esa instalación; en una clonación nueva con volúmenes vacíos no hace falta `down -v`.

```bash
docker compose down -v
docker compose up -d --build
docker compose ps
```

Confirmar los cinco servicios activos y mensajes llegando al crudo. Registrar la hora y dejar funcionar al menos 15 minutos con cron activo. Luego ejecutar:

```bash
docker compose stop producer
docker compose exec kafka /opt/kafka/bin/kafka-consumer-groups.sh \
    --bootstrap-server kafka:9092 --describe --group ingestion
```

Comprobar lag cero, consultar `processor.log` y esperar una corrida exitosa de cron posterior al drenado. Detener el processor para evitar cambios durante la verificación:

```bash
docker compose exec processor tail -n 20 /app/logs/processor.log
docker compose stop processor
```

Ejecutar:

```bash
docker compose run --rm --no-deps -T processor \
    /app/.venv/bin/python /app/ingestion/verify.py
```

El verificador reconstruye de forma independiente los conteos esperados desde `sent.log`, y compara por canción, por suscriptor/canción y por canción/fecha UTC. Lee PostgreSQL en una transacción `REPEATABLE READ` de solo lectura. Devuelve 0 si todos los conteos coinciden, 1 si existen diferencias y 2 si no pudo completar la verificación. Una fuente vacía no es evidencia de funcionamiento aunque sus conteos coincidan. `--sent-log` permite utilizar un archivo alternativo para pruebas aisladas.

Antes de certificar las consultas, detener cron y conservar el estado. Para auditar que las pruebas SQL no alteran registros, generar capturas ordenadas de los datos antes y después de ejecutarlas:

```bash
AUDIT_DIR=$(mktemp -d)
capturar_datos() (
    set -o pipefail
    docker compose exec -T postgres pg_dump -U admin -d spotify \
        --data-only --column-inserts \
        | grep '^INSERT INTO ' | LC_ALL=C sort > "$1"
)
capturar_datos "$AUDIT_DIR/antes.sql"
docker compose exec -T postgres psql -X -U admin -d spotify \
    -v ON_ERROR_STOP=1 -f /tests.sql
# Continuar solo si el comando anterior devuelve 0.
capturar_datos "$AUDIT_DIR/despues.sql"
diff -u "$AUDIT_DIR/antes.sql" "$AUDIT_DIR/despues.sql"
sha256sum "$AUDIT_DIR/antes.sql" "$AUDIT_DIR/despues.sql"
```

Las capturas deben coincidir y `diff` debe devolver 0. No se incluyen las secuencias; su avance durante las pruebas es normal. Para comparar únicamente los 89 registros originales, agregar al comando `pg_dump` las opciones `--exclude-table=public.subscriber_song_play` y `--exclude-table=public.song_daily_play`. En la certificación histórica de la Tarea 3, la huella de las capturas del catálogo fue `5bbc59ed2ed59780c1baf00369c9c4c0ebc08dc2873dfb5761ec01fece12d987`. Este valor corresponde a aquella certificación, no es una nueva huella calculada para la Tarea 4.

### 9.2. Evidencia real de la ejecución integral (Paso 9)

| Indicador | Resultado observado |
|---|---:|
| Originales enviados y recibidos | 973 |
| Mensajes crudos | 1 100 |
| Duplicados recibidos | 127 |
| Duplicados en sent.log | 0 |
| Skips únicos | 181 |
| Reproducciones válidas únicas | 792 |
| Total personal | 792 |
| Total diario | 792 |
| Checkpoint y tamaño del crudo | 174 224 bytes |
| Validaciones de integridad del pipeline | 7/7 |
| Validaciones de verify.py | 5/5 |
| Códigos de salida de ambas comprobaciones | 0 |

Se comprobaron los IDs y el contenido de todos los eventos originales en el crudo, la igualdad del checkpoint con el tamaño del archivo y la ausencia de lotes pendientes. Los resultados de las pruebas de regresión SQL y de comparación de datos antes/después fueron reportados como aprobados. Los conteos de la simulación varían entre ejecuciones. El ranking histórico de esta ejecución estuvo encabezado por Flowers, con 116 reproducciones válidas; el ranking semanal es una consulta distinta.

### 9.3. Salida real de `verify.py`

```text
INFO ============================================================
INFO SPOTIFY - VERIFICACIÓN DEL PIPELINE
INFO ============================================================
INFO Archivo de referencia: /app/logs/sent.log
INFO
INFO RESUMEN DE EVENTOS
INFO Líneas en sent.log: 973
INFO Eventos únicos: 973
INFO Duplicados en sent.log: 0
INFO Skips únicos: 181
INFO Reproducciones válidas: 792
INFO
INFO RECONCILIACIÓN POR CANCIÓN
INFO ------------------------------------------------------------------------------------
INFO ID       Canción                      Esperado   Personal     Diario   Estado
INFO ------------------------------------------------------------------------------------
INFO 101      Ella Baila Sola                   104        104        104       OK
INFO 102      TQG                                84         84         84       OK
INFO 103      Bzrp Music Sessions #53           103        103        103       OK
INFO 104      Flowers                           116        116        116       OK
INFO 105      Kill Bill                         105        105        105       OK
INFO 106      Tití Me Preguntó                  104        104        104       OK
INFO 107      Me Porto Bonito                    89         89         89       OK
INFO 108      Calor de Agosto                    87         87         87       OK
INFO ------------------------------------------------------------------------------------
INFO TOTAL                                      792        792        792
INFO
INFO VALIDACIONES
INFO OK - Originales vs historial personal por canción
INFO OK - Originales vs historial diario por canción
INFO OK - Consistencia entre las dos tablas
INFO OK - Conteos por suscriptor y canción
INFO OK - Conteos por canción y fecha UTC
INFO
INFO ============================================================
INFO RESULTADO: OK - 5 DE 5 VALIDACIONES APROBADAS
```

Código de salida: `0`. Esta salida corresponde a la certificación local, no a una ejecución en la clonación independiente.

### 9.4. Certificación independiente desde GitHub

La prueba de aceptación desde una clonación nueva se realizó con un `.env` local y recursos Compose independientes, utilizando el arranque automático, un intervalo de operación, drenado, `verify.py` y `tests.sql`. Se reportaron aprobadas las validaciones y la conservación de las 792 reproducciones del entorno original. No se publican cifras específicas de la clonación porque no se dispone de su salida numérica en esta documentación.

Para repetirla, utilizar una carpeta nueva, detener los servicios originales que ocupen el puerto 5432 sin eliminar sus volúmenes y aplicar las secciones 7 y 10.1 con un nombre Compose exclusivo (`docker compose -p spotify-cert-lab ...`). Verificar que el clon no incluya `.env` ni `.venv/`. La simulación generará resultados distintos: deben coincidir con su propio `sent.log`, no necesariamente con 792. Eliminar únicamente los recursos temporales después de comprobar el nombre del proyecto.

## 10. Limitaciones y consideraciones de producción

- El broker es de un nodo y el tópico tiene una partición; no hay alta disponibilidad. La infraestructura y los privilegios se diseñaron para desarrollo académico, no para producción.
- El crudo y el registro de identidades crecen sin rotación ni expiración; el verificador conserva los originales en memoria. A gran escala sería necesario implementar estrategias de retención, particionamiento y procesamiento más eficientes.
- La confirmación de Kafka y la escritura de sent.log no son atómicas; tampoco lo son SQLite y PostgreSQL como conjunto. El protocolo de lotes pendientes permite reintentar en las condiciones de escritor único establecidas, pero no sustituye respaldos coordinados ni transacciones distribuidas.
- El retraso de duplicados es programado en el productor; demoras de publicación pueden alterar el tiempo efectivo de llegada. Los duplicados pendientes pueden perderse al detener el simulador. Esto no elimina originales confirmados en condiciones normales.
- El archivo crudo presupone JSON de una línea, un solo escritor y ausencia de modificaciones externas. La identificación por inodo y tamaño no detecta todas las alteraciones posibles.
- Los agregados no permiten recuperar el historial por usuario y día ni la duración individual. El historial diario global permanece después de eliminar una cuenta. La eliminación de suscriptores se prueba con el pipeline detenido; no se certifica concurrencia con eliminaciones reales.
- Algunas cardinalidades mínimas del modelo original (perfil y biblioteca obligatorios, canciones con artista y álbumes con canciones) son reglas de negocio que no están garantizadas por las FK solas. Se mantienen las decisiones de la Tarea 3.
- Cron no proporciona por sí mismo reintentos de tareas, alertas ni recuperación de horarios omitidos. En producción habría que evaluar orquestación, monitoreo, mínimos privilegios, secretos, redes privadas, gestión de migraciones, respaldos y recuperación ante desastres.

## 11. Referencias

- Tarea 1: Diagrama conceptual de la base de datos de Spotify.
- Tarea 2: Normalización de la base de datos de Spotify.
- Tarea 3: Implementación de la base de datos de Spotify.
- Tarea 4: Reproducciones con Kafka.
- Repositorio base del curso: https://github.com/Pedro-Hdez/vet-clinic-db
- PostgreSQL: https://www.postgresql.org/docs/18/
- Apache Kafka: https://kafka.apache.org/documentation/
- Docker: https://docs.docker.com/
- Mermaid: https://mermaid.js.org/
- uv: https://docs.astral.sh/uv/