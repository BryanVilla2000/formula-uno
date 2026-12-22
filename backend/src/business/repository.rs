use std::future::Future;

use chrono::{DateTime, Utc};

use super::error::DomainError;
use super::model::Lap;

/// Lo que el dominio necesita del almacenamiento. El trait vive en `business`
/// (y no en `persistence`) para que la dependencia apunte hacia dentro:
/// PostgreSQL implementa lo que pide el negocio, no al revés.
///
/// Los métodos devuelven futuros `Send` para que el servicio pueda usarse desde
/// los handlers de un servidor multihilo.
pub trait RaceRepository: Send + Sync + 'static {
    fn driver_exists(&self, driver_id: &str)
    -> impl Future<Output = Result<bool, DomainError>> + Send;

    fn track_exists(&self, track_id: &str)
    -> impl Future<Output = Result<bool, DomainError>> + Send;

    /// Inserta la vuelta solo si su `id` no existe, de forma atómica.
    /// Devuelve `None` si la insertó, o `Some(existente)` si ya había una con ese `id`.
    fn insert_if_absent(
        &self,
        lap: &Lap,
    ) -> impl Future<Output = Result<Option<Lap>, DomainError>> + Send;

    fn laps_for_track(
        &self,
        track_id: &str,
    ) -> impl Future<Output = Result<Vec<Lap>, DomainError>> + Send;

    /// ¿Hay alguna vuelta de este circuito con `received_at` estrictamente posterior a `since`?
    fn has_laps_received_after(
        &self,
        track_id: &str,
        since: DateTime<Utc>,
    ) -> impl Future<Output = Result<bool, DomainError>> + Send;
}
