use std::fmt;

/// Errores del dominio. No saben nada de HTTP: `presentation` decide qué código
/// de estado corresponde a cada uno, y `code()` da el identificador estable que
/// ve el cliente.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DomainError {
    LapTooFast { lap_ms: i64 },
    UnknownDriver(String),
    UnknownTrack(String),
    /// Ya existe una vuelta con ese `id` pero con otros datos.
    IdConflict,
    InvalidBatchSize { size: usize },
    /// Falla el almacenamiento. Se trata aparte porque no es culpa de los datos
    /// del cliente y no debe confundirse con un rechazo.
    Repository(String),
}

impl DomainError {
    pub fn code(&self) -> &'static str {
        match self {
            DomainError::LapTooFast { .. } => "lap_too_fast",
            DomainError::UnknownDriver(_) => "unknown_driver",
            DomainError::UnknownTrack(_) => "unknown_track",
            DomainError::IdConflict => "id_conflict",
            DomainError::InvalidBatchSize { .. } => "invalid_batch_size",
            DomainError::Repository(_) => "internal_error",
        }
    }
}

impl fmt::Display for DomainError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            DomainError::LapTooFast { lap_ms } => write!(
                f,
                "lap_ms must be greater than {} (got {lap_ms})",
                super::MIN_LAP_MS
            ),
            DomainError::UnknownDriver(id) => write!(f, "unknown driver '{id}'"),
            DomainError::UnknownTrack(id) => write!(f, "unknown track '{id}'"),
            DomainError::IdConflict => {
                write!(f, "a lap with this id already exists with different data")
            }
            DomainError::InvalidBatchSize { size } => write!(
                f,
                "a batch must contain between 1 and {} laps (got {size})",
                super::MAX_BATCH_SIZE
            ),
            DomainError::Repository(msg) => write!(f, "storage error: {msg}"),
        }
    }
}

impl std::error::Error for DomainError {}
