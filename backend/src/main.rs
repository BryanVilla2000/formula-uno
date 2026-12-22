//! Punto de entrada: solo conecta las capas (persistence → business ← presentation).

mod business;
mod persistence;
mod presentation;

use std::sync::Arc;

use business::RaceService;
use persistence::PgRaceRepository;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let database_url = std::env::var("DATABASE_URL")
        .map_err(|_| "DATABASE_URL is not set (e.g. postgres://funo:funo@localhost:5432/funo)")?;
    let port = std::env::var("PORT").unwrap_or_else(|_| "8080".to_string());

    let repository = PgRaceRepository::connect(&database_url).await?;
    let service = Arc::new(RaceService::new(Arc::new(repository)));
    let app = presentation::router(service);

    let listener = tokio::net::TcpListener::bind(format!("0.0.0.0:{port}")).await?;
    println!("funo-backend listening on {}", listener.local_addr()?);
    axum::serve(listener, app)
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
        })
        .await?;
    Ok(())
}
