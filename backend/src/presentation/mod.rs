//! Capa de presentación: traduce entre HTTP y el dominio.
//!
//! Aquí no hay reglas de negocio. Cada handler convierte el JSON en tipos del
//! dominio, llama al servicio y convierte el resultado (o el error) en una
//! respuesta HTTP. Así las reglas se pueden probar sin levantar un servidor.

mod dto;
mod error;

use std::sync::Arc;

use axum::extract::rejection::{JsonRejection, QueryRejection};
use axum::extract::{Query, State};
use axum::http::StatusCode;
use axum::routing::{get, post};
use axum::{Json, Router};

use crate::business::{RaceRepository, RaceService, RegisterOutcome};
use dto::{
    BatchRequest, BatchResponse, LapRequest, LapResponse, LeaderboardQuery, LeaderboardResponse,
};
use error::ApiError;

type Service<R> = State<Arc<RaceService<R>>>;

pub fn router<R: RaceRepository>(service: Arc<RaceService<R>>) -> Router {
    Router::new()
        .route("/health", get(health))
        .route("/laps", post(post_lap::<R>))
        .route("/sync/batch", post(post_batch::<R>))
        .route("/leaderboard", get(get_leaderboard::<R>))
        .with_state(service)
}

async fn health() -> &'static str {
    "ok"
}

async fn post_lap<R: RaceRepository>(
    State(service): Service<R>,
    body: Result<Json<LapRequest>, JsonRejection>,
) -> Result<(StatusCode, Json<LapResponse>), ApiError> {
    let Json(request) = body?;
    match service.register_lap(request.into()).await? {
        RegisterOutcome::Created(lap) => Ok((StatusCode::CREATED, Json(lap.into()))),
        RegisterOutcome::Duplicate(lap) => Ok((StatusCode::OK, Json(lap.into()))),
    }
}

async fn post_batch<R: RaceRepository>(
    State(service): Service<R>,
    body: Result<Json<BatchRequest>, JsonRejection>,
) -> Result<Json<BatchResponse>, ApiError> {
    let Json(request) = body?;
    let laps = request.laps.into_iter().map(Into::into).collect();
    let results = service.sync_batch(laps).await?;
    Ok(Json(BatchResponse {
        results: results.into_iter().map(Into::into).collect(),
    }))
}

async fn get_leaderboard<R: RaceRepository>(
    State(service): Service<R>,
    query: Result<Query<LeaderboardQuery>, QueryRejection>,
) -> Result<Json<LeaderboardResponse>, ApiError> {
    let Query(q) = query?;
    let board = service
        .leaderboard(&q.track_id, q.updated_after)
        .await
        .map_err(ApiError::for_query)?;
    Ok(Json(board.into()))
}
