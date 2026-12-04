
# Spotify — Base de Datos Relacional

**Maestría en Ciencia de Datos**  
**Asignatura:** Ingeniería de Datos  
**Tarea 3:** Implementación de la Base de Datos de Spotify

---

## 1. Contexto del proyecto

Este proyecto implementa una base de datos relacional inspirada
en Spotify, utilizando PostgreSQL como sistema gestor de bases
de datos y Docker como plataforma de ejecución.

El modelo surge de los requerimientos de negocio planteados
por Laura durante la Tarea 1 y de la normalización de sus cuatro
exportaciones de datos, realizada durante la Tarea 2.

La base de datos permite administrar:

- Suscriptores y planes de suscripción.
- Perfiles y bibliotecas personales.
- Listas de reproducción.
- Canciones, artistas y álbumes.
- Créditos musicales.
- Canciones y álbumes guardados por los suscriptores.
- Catálogos de países.

El proyecto constituye un ejercicio académico y no representa
la arquitectura interna real de Spotify.

### Objetivos

- Implementar un modelo relacional normalizado.
- Garantizar la integridad de los datos mediante restricciones.
- Cargar los datos iniciales de manera automatizada.
- Responder las preguntas de negocio mediante consultas SQL.
- Implementar operaciones transaccionales de registro y eliminación.
- Garantizar la reproducibilidad de la base de datos.

---

## 2. Tecnologías utilizadas

| Tecnología | Responsabilidad |
|---|---|
| PostgreSQL 18 | Sistema gestor de bases de datos relacionales |
| SQL | Definición, manipulación y consulta de datos |
| PL/pgSQL | Implementación de pruebas de integridad |
| psql | Cliente de PostgreSQL desde la terminal |
| Docker | Ejecución aislada de PostgreSQL |
| Docker Compose | Configuración de la infraestructura |
| Bash | Automatización y certificación de datos |
| Mermaid | Elaboración de diagramas como código |
| Git | Control de versiones |
| GitHub | Publicación del repositorio |

El entorno de desarrollo utilizado fue Ubuntu sobre WSL2
en Windows, con Visual Studio Code como editor.

---

## 3. Estructura del repositorio

```text
bd-spotify/
├── db/
│   ├── 01_schema.sql
│   └── 02_seed.sql
├── docs/
│   ├── diagrama_conceptual.mmd
│   ├── diagrama_conceptual.png
│   ├── diagrama_er.mmd
│   └── diagrama_er.png
├── .env.example
├── .gitignore
├── docker-compose.yml
├── tests.sql
└── README.md
```

### Descripción de los archivos

| Archivo | Responsabilidad |
|---|---|
| `01_schema.sql` | Definición de tablas, llaves y restricciones |
| `02_seed.sql` | Carga automatizada de los datos iniciales |
| `diagrama_conceptual.mmd` | Código fuente del modelo conceptual |
| `diagrama_conceptual.png` | Representación gráfica del modelo conceptual |
| `diagrama_er.mmd` | Código fuente del diagrama ER |
| `diagrama_er.png` | Representación gráfica del esquema implementado |
| `.env.example` | Plantilla de variables de entorno |
| `.gitignore` | Exclusión de archivos locales y credenciales |
| `docker-compose.yml` | Configuración del servicio PostgreSQL |
| `tests.sql` | Consultas de negocio y pruebas funcionales |
| `README.md` | Documentación técnica del proyecto |

El archivo `.env` se genera localmente y no forma parte
del repositorio.

---

## 4. Modelo de datos

### 4.1. Diagrama conceptual

El diagrama conceptual representa las entidades, relaciones
y cardinalidades requeridas por el negocio.

![Diagrama conceptual de Spotify](docs/diagrama_conceptual.png)

### 4.2. Diagrama entidad-relación

El diagrama ER representa las tablas, atributos, tipos de datos,
llaves primarias, llaves foráneas y restricciones del esquema
implementado en PostgreSQL.

![Diagrama ER de Spotify](docs/diagrama_er.png)

Ambos diagramas se conservan también en formato Mermaid (.mmd)
para facilitar su actualización y control de versiones.

### 4.3. Inventario del esquema

| Elemento | Cantidad |
|---|---:|
| Entidades de negocio | 8 |
| Catálogos adicionales | 1 |
| Tablas asociativas | 5 |
| Total de tablas | 14 |
| Atributos | 45 |
| Llaves primarias | 14 |
| Llaves foráneas | 17 |
| Restricciones UNIQUE | 4 |
| Restricciones CHECK explícitas | 4 |

Los atributos son obligatorios, excepto `profiles.photo_path`,
que permite valores NULL.

### 4.4. Orden de dependencias

Las tablas se crean y se pueblan siguiendo cuatro niveles:

| Nivel | Tablas |
|---|---|
| 1 | countries, subscriptions, songs |
| 2 | artists, subscribers |
| 3 | albums, profiles, libraries, playlists |
| 4 | song_artist, song_album, playlist_song, library_song, library_album |

Este orden garantiza que las entidades referenciadas existan
antes de crear o insertar sus registros dependientes.

---

## 5. Decisiones y supuestos de diseño

### 5.1. Cambio del identificador del suscriptor

En el modelo normalizado de la Tarea 2 se utilizaba
`subscriber_email` como llave primaria de los suscriptores.

Durante la implementación se sustituyó por:

```sql
subscriber_id INTEGER GENERATED BY DEFAULT AS IDENTITY
    PRIMARY KEY
```

El correo electrónico se conserva como un atributo obligatorio
con restricción UNIQUE.

Las tablas `profiles`, `libraries` y `playlists` utilizan ahora
`subscriber_id` como llave foránea.

Este cambio permite:

- Separar la identidad interna del suscriptor de su correo.
- Modificar el correo sin actualizar las llaves foráneas.
- Utilizar identificadores numéricos generados automáticamente.
- Facilitar la integración con los eventos de reproducción
  previstos para la Tarea 4.

Durante la carga inicial, los identificadores se recuperan
dinámicamente mediante el correo electrónico, evitando depender
de valores numéricos establecidos manualmente.

### 5.2. Normalización

Se conserva el modelo normalizado hasta tercera forma normal
desarrollado durante la Tarea 2.

Las relaciones muchos a muchos se representan mediante
tablas asociativas con llaves primarias compuestas.

La información de países se centraliza en la tabla `countries`.

### 5.3. Duración de las canciones

Las duraciones originales, expresadas en formato minutos
y segundos, se transforman a segundos enteros.

Por ejemplo:

```text
3:17 = (3 × 60) + 17 = 197 segundos
```

La duración debe ser estrictamente positiva.

### 5.4. Reglas de negocio y supuestos

- Cada suscriptor pertenece a un único plan de suscripción.
- Cada suscriptor debe tener un perfil y una biblioteca,
  como regla de negocio.
- Un suscriptor puede crear cero o muchas playlists.
- Las playlists pueden tener nombres repetidos.
- Una canción no puede aparecer dos veces en la misma playlist.
- Dos canciones no pueden ocupar la misma posición
  dentro de una playlist.
- Una canción no puede aparecer dos veces en el mismo álbum.
- Dos canciones no pueden ocupar el mismo número de pista
  dentro de un álbum.
- Cada álbum pertenece exactamente a un artista.
- Una canción puede pertenecer a varios álbumes o a ninguno.
- Una canción debe tener al menos un artista asociado,
  como regla de negocio.
- Un álbum debe contener al menos una canción,
  como regla de negocio.
- Una biblioteca puede estar vacía.
- La fotografía de un perfil es opcional.
- Los precios de suscripción no pueden ser negativos.
- Las posiciones y números de pista deben ser positivos.
- No se utiliza ON DELETE CASCADE.
- No se modela el historial de precios de las suscripciones.
- Las imágenes se representan mediante rutas de archivos.

Los tamaños de los atributos VARCHAR fueron seleccionados
como decisiones de diseño para este ejercicio.

---

## 6. Datos iniciales

El archivo `db/02_seed.sql` contiene los datos derivados de
las cuatro exportaciones de Laura, normalizadas durante
la Tarea 2.

Se conservan los identificadores originales de canciones,
artistas, álbumes y playlists.

### 6.1. Inventario inicial

| Tabla | Registros |
|---|---:|
| countries | 5 |
| subscriptions | 4 |
| songs | 8 |
| artists | 11 |
| subscribers | 4 |
| albums | 6 |
| profiles | 4 |
| libraries | 4 |
| playlists | 5 |
| song_artist | 12 |
| song_album | 8 |
| playlist_song | 10 |
| library_song | 5 |
| library_album | 3 |
| **Total** | **89** |

### 6.2. Datos sintéticos

Se incorporaron dos registros sintéticos para satisfacer
los casos especiales solicitados en la Tarea 3:

| Entidad | Registro | Propósito |
|---|---|---|
| Suscripción | Estudiantil | Suscripción sin suscriptores |
| Artista | A11 - Adrian Trujillo | Artista sin canciones ni álbumes |

El precio de la suscripción Estudiantil, de $69 MXN mensuales,
es ficticio y no pretende representar una tarifa comercial real.

Los siguientes casos ya estaban presentes en los datos originales:

- Playlist vacía: playlist 13, Viaje.
- Canción sin álbum: canción 108, Calor de Agosto.
- Biblioteca vacía: L003, perteneciente a Marta.

Los registros temporales creados durante las pruebas
transaccionales no forman parte de los datos iniciales.

---

## 7. Instalación y ejecución

### 7.1. Requisitos previos

- Git.
- Docker Engine.
- Docker Compose.
- Una terminal compatible con Bash.

En Windows, se recomienda utilizar WSL2 con Ubuntu,
como en el entorno de desarrollo del proyecto.

Verificar la instalación:

```bash
git --version
docker --version
docker compose version
```

### 7.2. Obtener el proyecto

Clonar este repositorio utilizando su URL de GitHub.

```bash
git clone https://github.com/MikeAGuerrero/bd-spotify.git
cd bd-spotify
```

### 7.3. Configurar las variables de entorno

Crear el archivo local `.env`:

```bash
cp .env.example .env
chmod 600 .env
```

Editar `.env` y configurar las siguientes variables:

| Variable | Descripción |
|---|---|
| POSTGRES_USER | Usuario administrador de PostgreSQL |
| POSTGRES_PASSWORD | Contraseña local de PostgreSQL |
| POSTGRES_DB | Nombre de la base de datos |

Para ejecutar los comandos de esta documentación sin cambios,
conservar `admin` como usuario y `spotify` como base de datos.

El usuario debe establecer su propia contraseña local.
No se debe publicar el archivo `.env`.

### 7.4. Validar Docker Compose

```bash
docker compose config --quiet
```

### 7.5. Iniciar PostgreSQL

```bash
docker compose up -d
```

Comprobar el estado del contenedor:

```bash
docker compose ps
```

Consultar los registros de inicialización:

```bash
docker compose logs postgres
```

Verificar que PostgreSQL acepta conexiones:

```bash
docker compose exec postgres pg_isready \
    -h 127.0.0.1 -U admin -d spotify
```

Durante la primera inicialización de un volumen vacío,
PostgreSQL ejecuta automáticamente:

1. `db/01_schema.sql`
2. `db/02_seed.sql`

El servicio utiliza la imagen `postgres:18`, el puerto 5432
y el volumen persistente `datos`.

No se requiere instalar PostgreSQL directamente en Ubuntu.

### 7.6. Conectarse a la base de datos

```bash
docker compose exec postgres psql -U admin -d spotify
```

Consultar las tablas disponibles:

```sql
\dt
```

Consultar la estructura de una tabla:

```sql
\d subscribers
```

Salir de psql:

```sql
\q
```

### 7.7. Detener la infraestructura

```bash
docker compose down
```

Este comando elimina los contenedores y la red del proyecto,
pero conserva el volumen de datos.

### 7.8. Reconstruir desde cero

ADVERTENCIA: el siguiente procedimiento elimina los datos
almacenados en el volumen del proyecto.

Utilizar exclusivamente cuando se desee reconstruir
la base de datos a partir de los archivos SQL.

```bash
docker compose down -v
docker compose up -d
```

La reconstrucción genera nuevamente las 14 tablas
y sus 89 registros iniciales sin pasos manuales.

---

## 8. Pruebas funcionales

El archivo `tests.sql` contiene tres secciones de pruebas.

Para ejecutarlas:

```bash
docker compose exec postgres psql \
    -X -U admin -d spotify \
    -v ON_ERROR_STOP=1 \
    -f /tests.sql
```

Verificar el código de salida:

```bash
echo $?
```

El resultado esperado es `0`.

El archivo está diseñado para ejecutarse mediante psql,
ya que utiliza tanto sentencias SQL como metacomandos
propios de dicho cliente.

### 8.1. Sección A: Preguntas de negocio

| Pregunta | Resultado |
|---|---|
| Canciones y artistas de la playlist 10 | 3 canciones ordenadas con sus artistas |
| Suscriptores por plan | Familiar: 2, Gratuita: 1, Premium: 1, Estudiantil: 0 |
| Canciones sin álbum | Calor de Agosto |
| Contenido de las bibliotecas | 4 suscriptores con sus canciones y álbumes |
| Canción más escuchada | No disponible: faltan datos de reproducciones |

Para las consultas se utilizan JOIN, LEFT JOIN, GROUP BY,
COUNT, STRING_AGG, NOT EXISTS, CTE y COALESCE.

La presencia de una canción en playlists o bibliotecas
no representa una reproducción musical.

### 8.2. Sección B: Pruebas de integridad

| Prueba | Restricción | SQLSTATE esperado |
|---|---|---|
| B1 | PRIMARY KEY | 23505 |
| B2 | FOREIGN KEY | 23503 |
| B3 | UNIQUE | 23505 |
| B4 | NOT NULL | 23502 |
| B5 | CHECK | 23514 |
| B6 | PRIMARY KEY compuesta | 23505 |
| B7 | UNIQUE compuesta | 23505 |
| B8 | FOREIGN KEY en DELETE | 23503 |

Las pruebas utilizan bloques PL/pgSQL con manejo
de excepciones para comprobar que PostgreSQL rechaza
las operaciones inválidas.

Resultado obtenido: 8 de 8 pruebas aprobadas.

### 8.3. Sección C: Transacciones

| Prueba | Escenario | Resultado esperado |
|---|---|---|
| C1 | Registro exitoso | COMMIT |
| C2 | Registro fallido | ROLLBACK |
| C3 | Eliminación fallida | ROLLBACK |
| C4 | Eliminación exitosa | COMMIT |

El registro crea conjuntamente al suscriptor, su perfil
y su biblioteca.

La eliminación borra explícitamente todas las entidades
dependientes del suscriptor, conservando el catálogo musical.

Las operaciones se agrupan mediante transacciones
para garantizar su atomicidad.

Durante C2 y C3 aparecerán mensajes ERROR intencionales.
Estos corresponden a las violaciones de restricciones
que las pruebas están diseñadas para provocar.

Las pruebas deben terminar con un código de salida igual a 0.

Después de una ejecución exitosa, los registros temporales
son eliminados y se conservan los 89 registros iniciales.

La secuencia de identificadores puede avanzar durante las pruebas,
incluso cuando una transacción se revierte. Este comportamiento
es normal y no implica pérdida de registros.

Si una ejecución se interrumpe inesperadamente después de
un COMMIT de preparación, pueden permanecer datos de prueba.
Se debe revisar el estado de la base antes de repetir las pruebas.

---

## 9. Certificación local y reproducibilidad

Se realizó una prueba integral de reconstrucción de la base
de datos mediante los siguientes procedimientos:

1. Exportar los registros existentes mediante pg_dump.
2. Ordenar las instrucciones INSERT exportadas.
3. Eliminar el volumen de PostgreSQL.
4. Reconstruir el esquema y los datos iniciales.
5. Comparar los datos reconstruidos con los originales.
6. Ejecutar las pruebas funcionales.
7. Comparar nuevamente el contenido de las tablas.

### Resultados

| Verificación | Resultado |
|---|---|
| Registros antes de reconstruir | 89 |
| Registros después de reconstruir | 89 |
| Registros después de las pruebas | 89 |
| Comparación mediante diff antes y después de reconstruir | 0 |
| Comparación mediante diff después de las pruebas | 0 |
| Huellas SHA-256 | Idénticas |
| Protección del archivo .env | Verificada |

Las tres capturas de registros generaron la siguiente
huella SHA-256:

```text
5bbc59ed2ed59780c1baf00369c9c4c0ebc08dc2873dfb5761ec01fece12d987
```

La comparación considera el contenido de las tablas,
excluyendo el estado interno de las secuencias.

Este procedimiento demuestra que los datos iniciales
pueden reconstruirse de manera reproducible y que las
pruebas no alteran su contenido.

---

## 10. Limitaciones y recomendaciones para producción

### 10.1. Cardinalidades mínimas obligatorias

Existe una diferencia intencional entre algunas cardinalidades
del modelo conceptual y las garantizadas estructuralmente
por PostgreSQL.

| Relación | Regla conceptual | Esquema implementado |
|---|---|---|
| Suscriptor - Perfil | 1..1 | 0..1 |
| Suscriptor - Biblioteca | 1..1 | 0..1 |
| Canción - Créditos musicales | 1..N | 0..N |
| Álbum - Canciones asociadas | 1..N | 0..N |

Las llaves primarias, foráneas y restricciones UNIQUE
garantizan la integridad referencial y las cardinalidades
máximas de estas relaciones.

Sin embargo, no garantizan por sí solas la existencia
obligatoria de las entidades dependientes.

Las transacciones implementadas en `tests.sql` mantienen
la existencia del perfil y la biblioteca cuando el registro
y la eliminación se realizan mediante dichas operaciones.

Una inserción directa en `subscribers` podría crear un suscriptor
sin perfil ni biblioteca.

Asimismo, las cardinalidades mínimas de canciones y álbumes
fueron verificadas en los datos iniciales, pero no se encuentran
reforzadas estructuralmente para todas las operaciones futuras.

Para el alcance académico del proyecto se decidió conservar
esta implementación y documentar sus limitaciones.

### 10.2. Refinamiento recomendado

En una implementación de producción se recomienda evaluar:

- Llaves foráneas inversas diferibles para garantizar
  la existencia del perfil y la biblioteca al finalizar
  una transacción.
- Triggers de restricción diferibles para verificar
  cardinalidades mínimas que involucren múltiples registros.
- Procedimientos controlados para registrar y eliminar
  suscriptores.
- Permisos que impidan modificar directamente las tablas
  fuera de los procedimientos autorizados.
- Pruebas de concurrencia e integridad adicionales.

Estos mecanismos permitirían reforzar las reglas del negocio
sin impedir que las entidades dependientes se creen
progresivamente dentro de una transacción.

### 10.3. Seguridad e infraestructura

La infraestructura actual está diseñada para desarrollo
y aprendizaje, no para un despliegue directo en producción.

Antes de utilizarla en producción se recomienda:

- Restringir el acceso de red a PostgreSQL.
- Evitar publicar el puerto 5432 innecesariamente.
- Crear usuarios con privilegios mínimos.
- Utilizar un sistema seguro de administración de secretos.
- Implementar respaldos y recuperación ante desastres.
- Incorporar monitoreo y alertas.
- Gestionar cambios de esquema mediante migraciones.
- Fijar versiones o digests de las imágenes de Docker.
- Automatizar la ejecución de pruebas.

No se debe eliminar un volumen de producción como mecanismo
habitual de actualización del esquema.

---

## 11. Trabajo futuro

La siguiente etapa del proyecto corresponde a la Tarea 4:
procesamiento de eventos de reproducción mediante Apache Kafka.

Se incorporarán mecanismos para recibir, validar y procesar
eventos musicales, junto con las tablas necesarias para
almacenar los conteos de reproducciones.

Esto permitirá responder preguntas de negocio relacionadas
con el comportamiento de escucha de los suscriptores.

Dicha funcionalidad no forma parte de la implementación actual.

---

## 12. Referencias

- Tarea 1: Diagrama conceptual de la Base de Datos de Spotify.
- Tarea 2: Normalización de la Base de Datos de Spotify.
- Tarea 3: Implementación de la Base de Datos de Spotify.
- Repositorio de referencia del curso:
  https://github.com/Pedro-Hdez/vet-clinic-db
- Documentación oficial de PostgreSQL:
  https://www.postgresql.org/docs/18/
- Documentación oficial de Docker:
  https://docs.docker.com/
- Documentación de Mermaid:
  https://mermaid.js.org/
