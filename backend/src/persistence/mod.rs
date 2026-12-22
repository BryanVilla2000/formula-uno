//! Capa de persistencia: implementa `business::RaceRepository` con PostgreSQL.
//!
//! Solo traduce entre filas SQL y tipos del dominio; no decide nada. Usa
//! `sqlx::query` (no las macros `query!`) para que el proyecto compile sin una
//! base de datos activa.

use std::time::Duration;

use chrono::{DateTime, Utc};
use sqlx::postgres::{PgPool, PgPoolOptions, PgRow};
use sqlx::Row;

use crate::business::{DomainError, Lap, RaceRepository};

pub struct PgRaceRepository {
    pool: PgPool,
}

/// Los errores de SQL se convierten en un error de dominio genérico: el negocio
/// no necesita conocer los detalles de PostgreSQL, solo que el almacén falló.
fn storage(err: sqlx::Error) -> DomainError {
    DomainError::Repository(err.to_string())
}

fn lap_from_row(row: &PgRow) -> Result<Lap, sqlx::Error> {
    Ok(Lap {
        id: row.try_get("id")?,
        driver_id: row.try_get("driver_id")?,
        track_id: row.try_get("track_id")?,
        lap_ms: row.try_get("lap_ms")?,
        recorded_at: row.try_get("recorded_at")?,
        received_at: row.try_get("received_at")?,
    })
}

impl PgRaceRepository {
    /// Conecta (reintentando mientras PostgreSQL arranca) y aplica las migraciones.
    /// Las migraciones van incrustadas en el binario, así que la imagen de Docker
    /// no necesita la carpeta `migrations/`.
    pub async fn connect(database_url: &str) -> Result<Self, sqlx::Error> {
        let mut attempt = 1;
        let pool = loop {
            match PgPoolOptions::new()
                .max_connections(10)
                .acquire_timeout(Duration::from_secs(5))
                .connect(database_url)
                .await
            {
                Ok(pool) => break pool,
                Err(err) if attempt < 10 => {
                    eprintln!("database not ready (attempt {attempt}/10): {err}");
                    attempt += 1;
                    tokio::time::sleep(Duration::from_secs(2)).await;
                }
                Err(err) => return Err(err),
            }
        };

        sqlx::migrate!("./migrations").run(&pool).await?;
        Ok(Self { pool })
    }

    async fn exists(&self, sql: &str, id: &str) -> Result<bool, DomainError> {
        sqlx::query_scalar::<_, bool>(sql)
            .bind(id)
            .fetch_one(&self.pool)
            .await
            .map_err(storage)
    }
}

impl RaceRepository for PgRaceRepository {
    async fn driver_exists(&self, driver_id: &str) -> Result<bool, DomainError> {
        self.exists("SELECT EXISTS (SELECT 1 FROM drivers WHERE id = $1)", driver_id)
            .await
    }

    async fn track_exists(&self, track_id: &str) -> Result<bool, DomainError> {
        self.exists("SELECT EXISTS (SELECT 1 FROM tracks WHERE id = $1)", track_id)
            .await
    }

    async fn insert_if_absent(&self, lap: &Lap) -> Result<Option<Lap>, DomainError> {
        // ON CONFLICT DO NOTHING hace la inserción atómica: si dos peticiones con
        // el mismo id llegan a la vez, solo una inserta y la otra ve 0 filas.
        let inserted = sqlx::query(
            "INSERT INTO laps (id, driver_id, track_id, lap_ms, recorded_at, received_at)
             VALUES ($1, $2, $3, $4, $5, $6)
             ON CONFLICT (id) DO NOTHING",
        )
        .bind(lap.id)
        .bind(&lap.driver_id)
        .bind(&lap.track_id)
        .bind(lap.lap_ms)
        .bind(lap.recorded_at)
        .bind(lap.received_at)
        .execute(&self.pool)
        .await
        .map_err(storage)?
        .rows_affected();

        if inserted == 1 {
            return Ok(None);
        }

        let row = sqlx::query(
            "SELECT id, driver_id, track_id, lap_ms, recorded_at, received_at
             FROM laps WHERE id = $1",
        )
        .bind(lap.id)
        .fetch_one(&self.pool)
        .await
        .map_err(storage)?;
        lap_from_row(&row).map(Some).map_err(storage)
    }

    async fn laps_for_track(&self, track_id: &str) -> Result<Vec<Lap>, DomainError> {
        let rows = sqlx::query(
            "SELECT id, driver_id, track_id, lap_ms, recorded_at, received_at
             FROM laps WHERE track_id = $1",
        )
        .bind(track_id)
        .fetch_all(&self.pool)
        .await
        .map_err(storage)?;
        rows.iter()
            .map(lap_from_row)
            .collect::<Result<_, _>>()
            .map_err(storage)
    }

    async fn has_laps_received_after(
        &self,
        track_id: &str,
        since: DateTime<Utc>,
    ) -> Result<bool, DomainError> {
        sqlx::query_scalar::<_, bool>(
            "SELECT EXISTS (SELECT 1 FROM laps WHERE track_id = $1 AND received_at > $2)",
        )
        .bind(track_id)
        .bind(since)
        .fetch_one(&self.pool)
        .await
        .map_err(storage)
    }
}
