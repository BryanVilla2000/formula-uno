use axum::Json;
use axum::extract::rejection::{JsonRejection, QueryRejection};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use serde_json::json;

use crate::business::DomainError;

/// Error HTTP con el formato común `{ "error": { "code", "message" } }`.
/// Elegir el código de estado es tarea de esta capa: el dominio solo dice qué pasó.
#[derive(Debug)]
pub struct ApiError {
    status: StatusCode,
    code: &'static str,
    message: String,
}

impl ApiError {
    pub fn new(status: StatusCode, code: &'static str, message: impl Into<String>) -> Self {
        Self { status, code, message: message.into() }
    }

    /// En una consulta (GET), pedir un circuito inexistente es un recurso que no
    /// existe; al registrar una vuelta es un dato que incumple una regla (422).
    pub fn for_query(err: DomainError) -> Self {
        match err {
            DomainError::UnknownTrack(_) => {
                Self::new(StatusCode::NOT_FOUND, err.code(), err.to_string())
            }
            other => other.into(),
        }
    }
}

impl From<DomainError> for ApiError {
    fn from(err: DomainError) -> Self {
        let status = match &err {
            DomainError::LapTooFast { .. }
            | DomainError::UnknownDriver(_)
            | DomainError::UnknownTrack(_)
            | DomainError::InvalidBatchSize { .. } => StatusCode::UNPROCESSABLE_ENTITY,
            DomainError::IdConflict => StatusCode::CONFLICT,
            DomainError::Repository(detail) => {
                // El detalle técnico va al log, no al cliente.
                eprintln!("storage error: {detail}");
                return Self::new(
                    StatusCode::INTERNAL_SERVER_ERROR,
                    err.code(),
                    "internal storage error",
                );
            }
        };
        Self::new(status, err.code(), err.to_string())
    }
}

impl From<JsonRejection> for ApiError {
    fn from(r: JsonRejection) -> Self {
        Self::new(r.status(), "invalid_body", r.body_text())
    }
}

impl From<QueryRejection> for ApiError {
    fn from(r: QueryRejection) -> Self {
        Self::new(StatusCode::BAD_REQUEST, "invalid_query", r.body_text())
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let body = json!({ "error": { "code": self.code, "message": self.message } });
        (self.status, Json(body)).into_response()
    }
}
