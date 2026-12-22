# Fórmula Uno: tiempos de vuelta offline-first

Proyecto didáctico: un juego de tiempos de carrera estilo Fórmula 1 con pilotos,
equipos y circuitos **ficticios**.

- `backend/`: API en Rust (axum + sqlx + PostgreSQL) con arquitectura de 3 capas.
- `mobile/`: app Flutter offline-first que registra vueltas sin conexión y las sincroniza después.
- `blender/`: scripts que generan el monoplaza 3D (`mobile/assets/models/car.glb`).

## Arquitectura de la solución

```mermaid
flowchart LR
  subgraph Movil["App Flutter (offline-first)"]
    UI["ui/<br/>pantallas y widgets"] --> Logic["logic/<br/>simulación, clasificación,<br/>sincronización"]
    Logic --> Data["data/<br/>LapStore (SQLite)<br/>ApiClient (HTTP)"]
    Data --> SQLite[("SQLite<br/>laps · leaderboard_cache · sync_state")]
  end
  Data -- "POST /sync/batch<br/>GET /leaderboard" --> Pres
  subgraph API["Backend Rust"]
    Pres["presentation/<br/>axum: HTTP ⇄ dominio"] --> Bus["business/<br/>RaceService + reglas<br/>trait RaceRepository"]
    Per["persistence/<br/>PgRaceRepository (sqlx)"] -- implementa --> Bus
  end
  Per --> PG[("PostgreSQL<br/>drivers · tracks · laps")]
```

**Backend.** Las dependencias van en un solo sentido: `presentation → business ← persistence`.
`business` define el trait `RaceRepository` y no importa `axum` ni `sqlx`; `persistence`
lo implementa con PostgreSQL y `presentation` traduce entre JSON/HTTP y el dominio.
`main.rs` solo las conecta. Por eso las reglas se prueban con un repositorio en memoria.

**Móvil.** Toda vuelta se guarda primero en SQLite como `pending`, con un UUID generado
en el teléfono. La clasificación se lee siempre de SQLite (última tabla descargada +
vueltas locales marcadas como provisionales). Solo el botón **Sincronizar** usa la red.
Los widgets no ejecutan SQL ni HTTP; lo único que toman de `data/` es el catálogo fijo. Los
modelos comunes están en `logic/models.dart` y `data/` también los usa.

**Idempotencia de extremo a extremo.** El UUID de cada vuelta es la clave primaria en
PostgreSQL y la inserción es `ON CONFLICT DO NOTHING`. Reintentar un lote (porque se
cortó la red o se perdió la respuesta) devuelve `duplicate`, nunca crea filas nuevas.

**Clasificación incremental.** El servidor devuelve `server_time` (su hora, tomada antes
de consultar y menos 5 s de margen). El móvil la guarda junto con la tabla, en la misma
transacción, y la envía como `updated_after` la próxima vez; así no depende de su reloj.

### Diagrama de secuencia: sincronización (BCM)

Participantes según Borde, Control y Modelo:

| Tipo | App móvil | Backend |
|---|---|---|
| **Borde** | `LeaderboardPage`, `ApiClient` | `presentation/` |
| **Control** | `LeaderboardController`, `SyncService` | `RaceService` |
| **Modelo** | `LapStore`, `LocalLap` | `RaceRepository`, `Lap` |

```mermaid
sequenceDiagram
    autonumber
    actor U as Usuario
    box rgb(255,243,224) App móvil
        participant P as «borde»<br/>LeaderboardPage
        participant C as «control»<br/>LeaderboardController
        participant S as «control»<br/>SyncService
        participant M as «modelo»<br/>LapStore (SQLite)
        participant A as «borde»<br/>ApiClient
    end
    box rgb(227,242,253) Backend
        participant H as «borde»<br/>presentation (handlers)
        participant R as «control»<br/>RaceService
        participant D as «modelo»<br/>RaceRepository (PostgreSQL)
    end

    U->>P: pulsa Sincronizar
    P->>+C: sync()
    C->>+S: sync()
    S->>+M: pendingLaps()
    M-->>-S: List<LocalLap>

    alt hay conexión
        loop por cada lote de hasta 500 vueltas
            S->>+A: syncBatch(lote)
            A->>+H: POST /sync/batch
            H->>+R: sync_batch(laps)
            loop por cada vuelta
                R->>R: valida lap_ms > 40000
                R->>+D: driver_exists(), track_exists()
                D-->>-R: bool
                opt cumple las reglas
                    R->>+D: insert_if_absent(lap)
                    D-->>-R: nueva o ya existente
                end
            end
            R-->>-H: Vec<BatchItemResult>
            H-->>-A: 200 {results}
            A-->>-S: List<BatchResult>
            S->>+M: applyBatchResults(results)
            M-->>-S: synced o rejected
        end
        loop por cada circuito
            S->>+M: serverTime(trackId)
            M-->>-S: updated_after
            S->>+A: fetchLeaderboard(trackId, updated_after)
            A->>+H: GET /leaderboard
            H->>+R: leaderboard(track_id, updated_after)
            R->>+D: has_laps_received_after(), laps_for_track()
            D-->>-R: vueltas
            R->>R: build_standings()
            R-->>-H: Leaderboard
            H-->>-A: 200 {entries, server_time}
            A-->>-S: LeaderboardSnapshot
            S->>+M: saveLeaderboard(snapshot, syncedAt)
            M-->>-S: guardado en una transacción
        end
    else falla la red o el servidor
        A--xS: ApiException
        Note over S,M: lo no confirmado sigue pending
    end

    S-->>-C: SyncReport
    C->>+M: refresh(): cachedStandings(), lapsForTrack()
    M-->>-C: clasificación y vueltas locales
    C-->>-P: notifyListeners()
    P-->>U: muestra tabla y mensaje
```

El borde nunca accede a la base de datos y el modelo nunca llama al borde: siempre media un
control. `ApiClient` y `presentation/` se comunican entre sí porque son los bordes de dos
sistemas distintos unidos por HTTP. Única excepción: las pantallas leen directamente el
catálogo fijo (`data/catalog.dart`) para mostrar los nombres.

### Árbol de carpetas

```text
funo/
├── Cargo.toml                    # workspace de Rust (miembro: backend)
├── docker-compose.yml            # API + PostgreSQL
├── backend/
│   ├── Cargo.toml
│   ├── Dockerfile
│   ├── migrations/
│   │   ├── 0001_schema.sql       # tablas
│   │   └── 0002_catalog.sql      # 12 pilotos y 3 circuitos
│   └── src/
│       ├── main.rs               # solo conecta las capas
│       ├── presentation/         # CAPA 1: HTTP ⇄ dominio (axum)
│       │   ├── mod.rs            # rutas y handlers
│       │   ├── dto.rs            # JSON de entrada y salida
│       │   └── error.rs          # DomainError → código HTTP
│       ├── business/             # CAPA 2: reglas (sin axum ni sqlx)
│       │   ├── mod.rs            # constantes de las reglas
│       │   ├── model.rs          # Lap y demás tipos del dominio
│       │   ├── service.rs        # RaceService: casos de uso
│       │   ├── ranking.rs        # mejor vuelta, empates y puntos
│       │   ├── repository.rs     # trait RaceRepository
│       │   ├── error.rs          # DomainError
│       │   └── tests.rs          # pruebas con repositorio en memoria
│       └── persistence/          # CAPA 3: PostgreSQL (sqlx)
│           └── mod.rs            # PgRaceRepository
├── mobile/
│   ├── pubspec.yaml
│   ├── assets/
│   │   ├── models/car.glb        # monoplaza 3D
│   │   └── images/car_fallback.png
│   ├── lib/
│   │   ├── main.dart             # solo conecta las piezas
│   │   ├── config.dart           # API_URL
│   │   ├── ui/                   # pantallas y widgets (sin SQL ni HTTP)
│   │   │   ├── app.dart
│   │   │   ├── simulation_page.dart
│   │   │   ├── leaderboard_page.dart
│   │   │   ├── car_viewer.dart
│   │   │   └── format.dart
│   │   ├── logic/                # simulación, clasificación y sincronización
│   │   │   ├── models.dart
│   │   │   ├── lap_simulator.dart
│   │   │   ├── simulation_controller.dart
│   │   │   ├── leaderboard_controller.dart
│   │   │   ├── leaderboard_merger.dart
│   │   │   └── sync_service.dart
│   │   └── data/                 # acceso a datos
│   │       ├── local_database.dart  # esquema SQLite
│   │       ├── lap_store.dart       # único sitio con consultas SQL
│   │       ├── api_client.dart      # único sitio con HTTP
│   │       └── catalog.dart         # pilotos y circuitos
│   ├── test/
│   │   ├── sync_service_test.dart
│   │   ├── leaderboard_logic_test.dart
│   │   ├── car_viewer_test.dart
│   │   └── e2e_offline_sync_test.dart
│   └── android/ · ios/ · web/    # proyectos de cada plataforma
├── blender/                      # scripts que generan el modelo 3D
│   ├── build_car.py
│   └── render_fallback.py
└── scripts/
    ├── smoke_test.sh             # prueba de todos los endpoints
    └── serve_web.py              # sirve la versión web al teléfono
```

## Arrancar

Requisitos: Docker (con Compose), Rust 1.85+ y Flutter 3.47+ (probado con 3.50.3).

```bash
# API + PostgreSQL en http://localhost:8080 (aplica migraciones y catálogo al arrancar)
docker compose up --build

# Prueba de humo de todos los endpoints contra la API en marcha (guarda vueltas de prueba)
./scripts/smoke_test.sh
```

Para ejecutar la API fuera de Docker (con solo la base de datos en Docker):

```bash
docker compose up -d db
DATABASE_URL=postgres://funo:funo@localhost:5432/funo cargo run -p funo-backend
```

### App móvil

```bash
cd mobile
flutter pub get
flutter run                                             # emulador de Android (por defecto http://10.0.2.2:8080)
flutter run --dart-define=API_URL=http://localhost:8080 # simulador de iOS
flutter run --dart-define=API_URL=http://192.168.1.50:8080  # teléfono físico: IP del ordenador en la misma red
```

HTTP sin cifrar solo está permitido en desarrollo:

- **Android:** los builds *debug* y *profile* permiten tráfico sin cifrar
  (`android/app/src/debug/res/xml/network_security_config.xml`). El *release* solo lo
  permite hacia `localhost`, que es el servidor interno que usa el visor 3D.
- **iOS:** `NSAllowsLocalNetworking` permite HTTP solo a `localhost` y a la red local.

Uso: en **Simulación** elige piloto y circuito y pulsa **Iniciar / Registrar vuelta**
(8 s de vuelta acelerada; se guarda un tiempo de 60 000–95 000 ms). En **Clasificación**
verás la tabla, la última sincronización y cuántas vueltas quedan pendientes; pulsa
**Sincronizar** para enviarlas.

### Ver la app en un iPhone sin Mac (Safari)

Es un añadido al enunciado: la misma app compilada para navegador. SQLite funciona con
WebAssembly y guarda en el almacenamiento de Safari.

```bash
docker compose up -d
cd mobile && flutter build web --release --no-web-resources-cdn && cd ..
./scripts/serve_web.py                                  # muestra la dirección que hay que abrir
```

El teléfono y el ordenador deben estar en la misma wifi. Si la página no carga, abre el
puerto en el cortafuegos (`sudo ufw allow 8090/tcp`) o comparte internet desde el teléfono:
muchas wifis públicas o de aula aíslan los dispositivos entre sí. `serve_web.py` reenvía las
peticiones a la API, así que no hace falta CORS ni indicar `API_URL`.

Limitaciones de la versión web:

- La página se carga desde el ordenador. Si ya está abierta se pueden registrar vueltas sin
  conexión, pero no se puede volver a abrir en modo avión; para eso hace falta la app instalada.
- La imagen fija del coche solo aparece si el `.glb` falta, no si el visor falla al cargarlo.

`mobile/web/sqlite3.wasm` es SQLite compilado para el navegador. Lo descarga
`dart run sqflite_common_ffi_web:setup`; hay que repetirlo si se actualiza ese paquete (el
otro archivo que crea, `sqflite_sw.js`, no se usa).

### Modelo 3D

El modelo se genera con Blender y va dentro de la app (`mobile/assets/models/car.glb`),
así que funciona en modo avión. Para regenerarlo:

```bash
blender --background --factory-startup --python blender/build_car.py -- mobile/assets/models/car.glb
blender --background --factory-startup --python blender/render_fallback.py -- \
    mobile/assets/models/car.glb mobile/assets/images/car_fallback.png
```

El segundo comando comprueba que el `.glb` se importa bien y genera la imagen fija que
la app muestra si el modelo no está disponible.

## Probar

```bash
cargo test                                   # reglas de negocio, sin PostgreSQL
cargo clippy --all-targets -- -D warnings
cd mobile && flutter analyze && flutter test # sincronización con SQLite en memoria y HTTP simulado
```

Prueba de extremo a extremo de la app contra la API real (con `docker compose up` en
marcha). Usa el código de la app sin interfaz: registra 3 vueltas sin red, cierra y
reabre la base SQLite, comprueba la clasificación provisional, sincroniza y verifica
que las vueltas están en `GET /leaderboard`. Sin la variable, `flutter test` la omite.

```bash
cd mobile && E2E_API_URL=http://localhost:8080 flutter test test/e2e_offline_sync_test.dart
```

### Criterios de aceptación

| Criterio | Estado |
|---|---|
| `cargo test` sin PostgreSQL y `clippy` sin avisos | Comprobado |
| `business/` sin referencias a `axum` ni `sqlx` | Comprobado |
| Docker Compose deja la API en el puerto 8080 | Comprobado |
| Enviar dos veces el mismo lote no duplica | Comprobado con PostgreSQL |
| `flutter analyze` y `flutter test` sin errores | Comprobado |
| 3 vueltas en modo avión, cerrar, reabrir y verlas | Comprobado con la prueba de extremo a extremo; falta en un teléfono |
| Al sincronizar quedan `synced` y salen en `GET /leaderboard` | Comprobado con la prueba de extremo a extremo; falta en un teléfono |

La versión web se probó en Chrome con pantalla de móvil: registrar, recargar, sincronizar
con la API apagada y con la API encendida.

## API

Todos los errores tienen la forma `{ "error": { "code": "...", "message": "..." } }`.

### `POST /laps`

```bash
curl -i -X POST localhost:8080/laps -H 'Content-Type: application/json' -d '{
  "id": "2f1c7d0e-8d43-4c3e-9b8a-0a6e1f3b9c11",
  "driver_id": "drv-01", "track_id": "trk-costa",
  "lap_ms": 71234, "recorded_at": "2026-01-01T11:59:00Z"
}'
```

| Caso | Respuesta |
|---|---|
| Vuelta nueva | `201` con la vuelta (incluye `received_at`) |
| Mismo `id` y mismos datos | `200` con la vuelta ya guardada |
| Mismo `id` y datos distintos | `409` `id_conflict` |
| Regla incumplida | `422` `lap_too_fast` / `unknown_driver` / `unknown_track` |
| JSON mal formado o incompleto | `400` / `422` `invalid_body` |
| Falta `Content-Type: application/json` | `415` `invalid_body` |

### `POST /sync/batch`

```bash
curl -s -X POST localhost:8080/sync/batch -H 'Content-Type: application/json' -d '{
  "laps": [
    {"id": "6b0d1f6e-1d5c-4a35-9a39-5d5b9d1f0a01", "driver_id": "drv-02", "track_id": "trk-costa", "lap_ms": 72000, "recorded_at": "2026-01-01T12:00:00Z"},
    {"id": "6b0d1f6e-1d5c-4a35-9a39-5d5b9d1f0a02", "driver_id": "drv-03", "track_id": "trk-costa", "lap_ms": 39000, "recorded_at": "2026-01-01T12:01:00Z"}
  ]
}'
# {"results":[{"id":"…01","status":"accepted"},{"id":"…02","status":"rejected","reason":"lap_too_fast"}]}
```

Entre 1 y 500 vueltas (si no, `422` `invalid_batch_size`). Siempre `200` con un resultado
por vuelta, en el mismo orden.

### `GET /leaderboard`

```bash
curl -s 'localhost:8080/leaderboard?track_id=trk-costa'
curl -s -G localhost:8080/leaderboard --data-urlencode track_id=trk-costa \
     --data-urlencode updated_after=2026-01-01T12:00:00Z
```

Sin cambios desde `updated_after` responde `"changed": false` y `entries` vacío. Sin
`track_id`: `400` `invalid_query`. Circuito inexistente: `404` `unknown_track`.

### `GET /health`

Devuelve `ok`. Sirve para comprobar que la API está levantada.

## Catálogo

12 pilotos (`drv-01` … `drv-12`) y 3 circuitos (`trk-costa`, `trk-sierra`, `trk-bahia`),
definidos en `backend/migrations/0002_catalog.sql` y copiados en `mobile/lib/data/catalog.dart`.

## Decisiones no definidas en el enunciado

- **Cuerpo de `POST /sync/batch`:** `{ "laps": [...] }`. Un objeto (y no un array suelto)
  deja sitio para añadir campos sin romper el contrato.
- **JSON mal formado en un lote** rechaza la petición entera (`400`/`422`). La regla "una
  vuelta inválida no cancela el resto" se aplica a vueltas que incumplen reglas de negocio;
  la app siempre envía JSON bien formado.
- **Fallo de la base de datos a mitad de lote:** se corta el lote con `500`. Reintentar es
  seguro porque es idempotente.
- **Precisión de fechas:** `recorded_at` y `server_time` se recortan a microsegundos
  (la precisión de PostgreSQL y de Dart), para que un reenvío idéntico se reconozca como tal.
- **`received_at` en la petición:** se ignora si llega; la asigna siempre el servidor.
- **Circuito inexistente en `GET /leaderboard`:** `404` (es un recurso que no existe); al
  registrar una vuelta es `422` (es un dato que incumple una regla).
- **No hay `CHECK (lap_ms > 40000)` en la base de datos:** la regla vive solo en `business/`.
- **Clasificación provisional en el móvil:** combina la última tabla descargada con las
  vueltas locales no rechazadas y recalcula puntos con la misma tabla del servidor. Las
  filas del servidor no traen `recorded_at`, así que en un empate de tiempos quedan por
  delante de las locales.
- **Vueltas rechazadas** se muestran en la clasificación con su motivo, pero no puntúan.
- **`GET /health`** se añadió para comprobar que la API está levantada.
- **Imagen fija del coche:** se muestra `assets/images/car_fallback.png` si el `.glb` no
  está en el paquete o si el visor web (WebView) avisa de que no pudo cargarlo. El aviso
  llega por un canal de JavaScript (`CarStatus`, en `ui/car_viewer.dart`).
