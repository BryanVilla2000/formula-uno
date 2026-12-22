use chrono::{DateTime, DurationRound, TimeDelta, Utc};
use uuid::Uuid;

/// Una vuelta tal como llega del móvil, antes de que el servidor la acepte.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewLap {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
}

impl NewLap {
    /// PostgreSQL guarda las fechas con precisión de microsegundos. Recortar aquí,
    /// en el dominio, garantiza que un reenvío idéntico compare igual con lo que ya
    /// está guardado, sea cual sea el almacenamiento que haya detrás.
    pub fn normalized(mut self) -> Self {
        self.recorded_at = self
            .recorded_at
            .duration_trunc(TimeDelta::microseconds(1))
            .unwrap_or(self.recorded_at);
        self
    }

    pub fn into_lap(self, received_at: DateTime<Utc>) -> Lap {
        Lap {
            id: self.id,
            driver_id: self.driver_id,
            track_id: self.track_id,
            lap_ms: self.lap_ms,
            recorded_at: self.recorded_at,
            received_at,
        }
    }
}

/// Una vuelta ya registrada; `received_at` lo asigna siempre el servidor.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Lap {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
    pub received_at: DateTime<Utc>,
}

impl Lap {
    /// Dos envíos son "el mismo" si coinciden los datos que manda el móvil;
    /// `received_at` no cuenta porque lo pone el servidor en cada intento.
    pub fn same_data_as(&self, new: &NewLap) -> bool {
        self.driver_id == new.driver_id
            && self.track_id == new.track_id
            && self.lap_ms == new.lap_ms
            && self.recorded_at == new.recorded_at
    }
}

/// Resultado de registrar una vuelta que cumple las reglas.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RegisterOutcome {
    Created(Lap),
    /// Mismo `id` y mismos datos: se devuelve lo ya guardado, sin duplicar.
    Duplicate(Lap),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BatchStatus {
    Accepted,
    Duplicate,
    Rejected { reason: &'static str },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BatchItemResult {
    pub id: Uuid,
    pub status: BatchStatus,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LeaderboardEntry {
    pub position: u32,
    pub driver_id: String,
    pub best_lap_ms: i64,
    pub points: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Leaderboard {
    pub track_id: String,
    pub changed: bool,
    pub server_time: DateTime<Utc>,
    pub entries: Vec<LeaderboardEntry>,
}
