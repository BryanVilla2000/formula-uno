//! Formas JSON de la API. Se mantienen separadas de los tipos del dominio para
//! que cambiar el contrato HTTP no obligue a tocar el negocio, y viceversa.

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::business::{
    BatchItemResult, BatchStatus, Lap, Leaderboard, LeaderboardEntry, NewLap,
};

/// Vuelta que envía el móvil. No incluye `received_at`: si llegara, serde la
/// ignora, porque esa fecha la decide siempre el servidor.
#[derive(Debug, Deserialize)]
pub struct LapRequest {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
}

impl From<LapRequest> for NewLap {
    fn from(r: LapRequest) -> Self {
        NewLap {
            id: r.id,
            driver_id: r.driver_id,
            track_id: r.track_id,
            lap_ms: r.lap_ms,
            recorded_at: r.recorded_at,
        }
    }
}

#[derive(Debug, Serialize)]
pub struct LapResponse {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
    pub received_at: DateTime<Utc>,
}

impl From<Lap> for LapResponse {
    fn from(l: Lap) -> Self {
        LapResponse {
            id: l.id,
            driver_id: l.driver_id,
            track_id: l.track_id,
            lap_ms: l.lap_ms,
            recorded_at: l.recorded_at,
            received_at: l.received_at,
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct BatchRequest {
    pub laps: Vec<LapRequest>,
}

#[derive(Debug, Serialize)]
pub struct BatchItemResponse {
    pub id: Uuid,
    pub status: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reason: Option<&'static str>,
}

impl From<BatchItemResult> for BatchItemResponse {
    fn from(r: BatchItemResult) -> Self {
        let (status, reason) = match r.status {
            BatchStatus::Accepted => ("accepted", None),
            BatchStatus::Duplicate => ("duplicate", None),
            BatchStatus::Rejected { reason } => ("rejected", Some(reason)),
        };
        BatchItemResponse { id: r.id, status, reason }
    }
}

#[derive(Debug, Serialize)]
pub struct BatchResponse {
    pub results: Vec<BatchItemResponse>,
}

#[derive(Debug, Deserialize)]
pub struct LeaderboardQuery {
    pub track_id: String,
    pub updated_after: Option<DateTime<Utc>>,
}

#[derive(Debug, Serialize)]
pub struct LeaderboardEntryResponse {
    pub position: u32,
    pub driver_id: String,
    pub best_lap_ms: i64,
    pub points: u32,
}

impl From<LeaderboardEntry> for LeaderboardEntryResponse {
    fn from(e: LeaderboardEntry) -> Self {
        LeaderboardEntryResponse {
            position: e.position,
            driver_id: e.driver_id,
            best_lap_ms: e.best_lap_ms,
            points: e.points,
        }
    }
}

#[derive(Debug, Serialize)]
pub struct LeaderboardResponse {
    pub track_id: String,
    pub changed: bool,
    pub server_time: DateTime<Utc>,
    pub entries: Vec<LeaderboardEntryResponse>,
}

impl From<Leaderboard> for LeaderboardResponse {
    fn from(b: Leaderboard) -> Self {
        LeaderboardResponse {
            track_id: b.track_id,
            changed: b.changed,
            server_time: b.server_time,
            entries: b.entries.into_iter().map(Into::into).collect(),
        }
    }
}
