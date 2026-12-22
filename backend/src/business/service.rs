use std::sync::Arc;

use chrono::{DateTime, DurationRound, TimeDelta, Utc};

use super::error::DomainError;
use super::model::{
    BatchItemResult, BatchStatus, Leaderboard, NewLap, RegisterOutcome,
};
use super::ranking::build_standings;
use super::repository::RaceRepository;
use super::{MAX_BATCH_SIZE, MIN_LAP_MS, SERVER_TIME_MARGIN_SECS};

/// Casos de uso de la carrera. Todas las reglas viven aquí para que cualquier
/// entrada (HTTP hoy, otra cosa mañana) las aplique igual.
pub struct RaceService<R: RaceRepository> {
    repo: Arc<R>,
}

impl<R: RaceRepository> RaceService<R> {
    pub fn new(repo: Arc<R>) -> Self {
        Self { repo }
    }

    async fn validate(&self, lap: &NewLap) -> Result<(), DomainError> {
        if lap.lap_ms <= MIN_LAP_MS {
            return Err(DomainError::LapTooFast { lap_ms: lap.lap_ms });
        }
        if !self.repo.driver_exists(&lap.driver_id).await? {
            return Err(DomainError::UnknownDriver(lap.driver_id.clone()));
        }
        if !self.repo.track_exists(&lap.track_id).await? {
            return Err(DomainError::UnknownTrack(lap.track_id.clone()));
        }
        Ok(())
    }

    /// Registra una vuelta. Es idempotente por `id`: el móvil puede reintentar
    /// sin miedo a duplicar, y solo se queja si el mismo `id` trae datos distintos.
    pub async fn register_lap(&self, new: NewLap) -> Result<RegisterOutcome, DomainError> {
        let new = new.normalized();
        self.validate(&new).await?;

        let lap = new.clone().into_lap(Utc::now());
        match self.repo.insert_if_absent(&lap).await? {
            None => Ok(RegisterOutcome::Created(lap)),
            Some(existing) if existing.same_data_as(&new) => {
                Ok(RegisterOutcome::Duplicate(existing))
            }
            Some(_) => Err(DomainError::IdConflict),
        }
    }

    /// Procesa un lote vuelta a vuelta: un rechazo no cancela las demás. Solo un
    /// fallo del almacenamiento corta el lote, porque entonces ningún resultado
    /// sería fiable y el móvil debe reintentar todo (es seguro: es idempotente).
    pub async fn sync_batch(&self, laps: Vec<NewLap>) -> Result<Vec<BatchItemResult>, DomainError> {
        if laps.is_empty() || laps.len() > MAX_BATCH_SIZE {
            return Err(DomainError::InvalidBatchSize { size: laps.len() });
        }

        let mut results = Vec::with_capacity(laps.len());
        for lap in laps {
            let id = lap.id;
            let status = match self.register_lap(lap).await {
                Ok(RegisterOutcome::Created(_)) => BatchStatus::Accepted,
                Ok(RegisterOutcome::Duplicate(_)) => BatchStatus::Duplicate,
                Err(err @ DomainError::Repository(_)) => return Err(err),
                Err(err) => BatchStatus::Rejected { reason: err.code() },
            };
            results.push(BatchItemResult { id, status });
        }
        Ok(results)
    }

    /// Clasificación de un circuito. Si algo cambió devuelve la tabla completa:
    /// una sola vuelta nueva puede mover posiciones y puntos de todos.
    pub async fn leaderboard(
        &self,
        track_id: &str,
        updated_after: Option<DateTime<Utc>>,
    ) -> Result<Leaderboard, DomainError> {
        // Se toma antes de consultar y con margen, para que una vuelta que se
        // esté guardando justo ahora no quede fuera de la siguiente consulta.
        // Se recorta a microsegundos (la precisión de PostgreSQL y de Dart) hacia
        // abajo: como mucho provoca descargar la tabla una vez de más, nunca perder cambios.
        let server_time = Utc::now() - TimeDelta::seconds(SERVER_TIME_MARGIN_SECS);
        let server_time = server_time
            .duration_trunc(TimeDelta::microseconds(1))
            .unwrap_or(server_time);

        if !self.repo.track_exists(track_id).await? {
            return Err(DomainError::UnknownTrack(track_id.to_string()));
        }

        let changed = match updated_after {
            None => true,
            Some(since) => self.repo.has_laps_received_after(track_id, since).await?,
        };

        let entries = if changed {
            build_standings(&self.repo.laps_for_track(track_id).await?)
        } else {
            Vec::new()
        };

        Ok(Leaderboard {
            track_id: track_id.to_string(),
            changed,
            server_time,
            entries,
        })
    }
}
