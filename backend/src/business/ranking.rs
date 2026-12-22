use std::cmp::Ordering;
use std::collections::HashMap;

use super::POINTS_BY_POSITION;
use super::model::{Lap, LeaderboardEntry};

/// Orden de dos vueltas: menor tiempo, luego `recorded_at` más antiguo y, como
/// último desempate, el `id`. Así el resultado es total y no depende del orden
/// en que llegaron las filas.
fn compare(a: &Lap, b: &Lap) -> Ordering {
    a.lap_ms
        .cmp(&b.lap_ms)
        .then(a.recorded_at.cmp(&b.recorded_at))
        .then(a.id.cmp(&b.id))
}

pub fn points_for_position(position: u32) -> u32 {
    position
        .checked_sub(1)
        .and_then(|i| POINTS_BY_POSITION.get(i as usize))
        .copied()
        .unwrap_or(0)
}

/// Clasificación de un circuito: la mejor vuelta de cada piloto, ordenadas.
/// Es una función pura para poder probarla sin base de datos.
pub fn build_standings(laps: &[Lap]) -> Vec<LeaderboardEntry> {
    let mut best: HashMap<&str, &Lap> = HashMap::new();
    for lap in laps {
        best.entry(lap.driver_id.as_str())
            .and_modify(|current| {
                if compare(lap, current) == Ordering::Less {
                    *current = lap;
                }
            })
            .or_insert(lap);
    }

    let mut ranked: Vec<&Lap> = best.into_values().collect();
    ranked.sort_by(|a, b| compare(a, b));

    ranked
        .into_iter()
        .zip(1u32..)
        .map(|(lap, position)| LeaderboardEntry {
            position,
            driver_id: lap.driver_id.clone(),
            best_lap_ms: lap.lap_ms,
            points: points_for_position(position),
        })
        .collect()
}
