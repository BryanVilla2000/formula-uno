CREATE TABLE drivers (
    id   TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    team TEXT NOT NULL
);

CREATE TABLE tracks (
    id      TEXT PRIMARY KEY,
    name    TEXT NOT NULL,
    country TEXT NOT NULL
);

-- `id` lo genera el móvil y es la clave de idempotencia: la clave primaria hace
-- que dos envíos simultáneos de la misma vuelta no puedan duplicarla.
-- La regla de lap_ms no se repite aquí como CHECK: vive en la capa de negocio.
CREATE TABLE laps (
    id          UUID PRIMARY KEY,
    driver_id   TEXT        NOT NULL REFERENCES drivers (id),
    track_id    TEXT        NOT NULL REFERENCES tracks (id),
    lap_ms      BIGINT      NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL,
    received_at TIMESTAMPTZ NOT NULL
);

-- La clasificación filtra por circuito y pregunta por cambios según received_at.
CREATE INDEX laps_track_received_idx ON laps (track_id, received_at);
