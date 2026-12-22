//! Capa de negocio: reglas y casos de uso.
//!
//! No importa el framework web ni el driver SQL. Así las reglas se prueban sin servidor ni base de
//! datos, y cambiar el framework web o el motor SQL no obliga a tocarlas.

mod error;
mod model;
mod ranking;
mod repository;
mod service;

#[cfg(test)]
mod tests;

pub use error::DomainError;
pub use model::{
    BatchItemResult, BatchStatus, Lap, Leaderboard, LeaderboardEntry, NewLap, RegisterOutcome,
};
pub use repository::RaceRepository;
pub use service::RaceService;

/// Una vuelta debe durar más que esto. Por debajo se considera imposible
/// (error del cronómetro o trampa).
pub const MIN_LAP_MS: i64 = 40_000;

/// Puntos de los 10 primeros; del 11.º en adelante no se puntúa.
pub const POINTS_BY_POSITION: [u32; 10] = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

/// Máximo de vueltas por lote de sincronización.
pub const MAX_BATCH_SIZE: usize = 500;

/// Margen que se resta a `server_time` para no perder vueltas que se estén
/// guardando mientras se calcula la clasificación.
pub const SERVER_TIME_MARGIN_SECS: i64 = 5;
