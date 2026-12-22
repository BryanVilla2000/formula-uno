//! Pruebas del negocio con un repositorio en memoria: no necesitan PostgreSQL.

use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex};

use chrono::{DateTime, TimeDelta, TimeZone, Utc};
use uuid::Uuid;

use super::*;

#[derive(Default)]
struct InMemoryRepo {
    drivers: HashSet<String>,
    tracks: HashSet<String>,
    laps: Mutex<HashMap<Uuid, Lap>>,
}

impl InMemoryRepo {
    fn with_catalog() -> Self {
        Self {
            drivers: (1..=12).map(|i| format!("drv-{i:02}")).collect(),
            tracks: ["trk-costa", "trk-sierra", "trk-bahia"]
                .into_iter()
                .map(String::from)
                .collect(),
            laps: Mutex::default(),
        }
    }

    fn len(&self) -> usize {
        self.laps.lock().unwrap().len()
    }
}

impl RaceRepository for InMemoryRepo {
    async fn driver_exists(&self, driver_id: &str) -> Result<bool, DomainError> {
        Ok(self.drivers.contains(driver_id))
    }

    async fn track_exists(&self, track_id: &str) -> Result<bool, DomainError> {
        Ok(self.tracks.contains(track_id))
    }

    async fn insert_if_absent(&self, lap: &Lap) -> Result<Option<Lap>, DomainError> {
        let mut laps = self.laps.lock().unwrap();
        if let Some(existing) = laps.get(&lap.id) {
            return Ok(Some(existing.clone()));
        }
        laps.insert(lap.id, lap.clone());
        Ok(None)
    }

    async fn laps_for_track(&self, track_id: &str) -> Result<Vec<Lap>, DomainError> {
        let laps = self.laps.lock().unwrap();
        Ok(laps.values().filter(|l| l.track_id == track_id).cloned().collect())
    }

    async fn has_laps_received_after(
        &self,
        track_id: &str,
        since: DateTime<Utc>,
    ) -> Result<bool, DomainError> {
        let laps = self.laps.lock().unwrap();
        Ok(laps.values().any(|l| l.track_id == track_id && l.received_at > since))
    }
}

fn setup() -> (Arc<InMemoryRepo>, RaceService<InMemoryRepo>) {
    let repo = Arc::new(InMemoryRepo::with_catalog());
    (repo.clone(), RaceService::new(repo))
}

fn t0() -> DateTime<Utc> {
    Utc.with_ymd_and_hms(2026, 1, 1, 12, 0, 0).unwrap()
}

fn lap(driver: u32, lap_ms: i64) -> NewLap {
    NewLap {
        id: Uuid::new_v4(),
        driver_id: format!("drv-{driver:02}"),
        track_id: "trk-costa".to_string(),
        lap_ms,
        recorded_at: t0(),
    }
}

// ---------- límite de lap_ms ----------

#[tokio::test]
async fn lap_of_exactly_40000_ms_is_rejected() {
    let (repo, svc) = setup();
    let err = svc.register_lap(lap(1, 40_000)).await.unwrap_err();
    assert_eq!(err, DomainError::LapTooFast { lap_ms: 40_000 });
    assert_eq!(repo.len(), 0);
}

#[tokio::test]
async fn lap_of_40001_ms_is_accepted() {
    let (repo, svc) = setup();
    let outcome = svc.register_lap(lap(1, 40_001)).await.unwrap();
    assert!(matches!(outcome, RegisterOutcome::Created(_)));
    assert_eq!(repo.len(), 1);
}

#[tokio::test]
async fn unknown_driver_and_track_are_rejected() {
    let (_, svc) = setup();
    let mut bad_driver = lap(1, 70_000);
    bad_driver.driver_id = "drv-99".into();
    assert_eq!(
        svc.register_lap(bad_driver).await.unwrap_err().code(),
        "unknown_driver"
    );

    let mut bad_track = lap(1, 70_000);
    bad_track.track_id = "trk-luna".into();
    assert_eq!(
        svc.register_lap(bad_track).await.unwrap_err().code(),
        "unknown_track"
    );
}

// ---------- idempotencia ----------

#[tokio::test]
async fn identical_resend_is_a_duplicate_and_not_stored_twice() {
    let (repo, svc) = setup();
    let original = lap(1, 70_000);

    let first = svc.register_lap(original.clone()).await.unwrap();
    let second = svc.register_lap(original).await.unwrap();

    let RegisterOutcome::Created(created) = first else { panic!("expected Created") };
    assert_eq!(second, RegisterOutcome::Duplicate(created));
    assert_eq!(repo.len(), 1);
}

#[tokio::test]
async fn resend_with_same_id_but_different_data_is_a_conflict() {
    let (repo, svc) = setup();
    let original = lap(1, 70_000);
    svc.register_lap(original.clone()).await.unwrap();

    let mut changed = original;
    changed.lap_ms = 69_000;
    assert_eq!(svc.register_lap(changed).await.unwrap_err(), DomainError::IdConflict);
    assert_eq!(repo.len(), 1);
}

#[tokio::test]
async fn resend_with_sub_microsecond_difference_is_still_a_duplicate() {
    let (_, svc) = setup();
    let original = lap(1, 70_000);
    svc.register_lap(original.clone()).await.unwrap();

    let mut resend = original;
    resend.recorded_at += TimeDelta::nanoseconds(300);
    assert!(matches!(
        svc.register_lap(resend).await.unwrap(),
        RegisterOutcome::Duplicate(_)
    ));
}

// ---------- lotes ----------

#[tokio::test]
async fn batch_mixes_accepted_duplicate_and_rejected_without_aborting() {
    let (repo, svc) = setup();
    let already = lap(1, 70_000);
    svc.register_lap(already.clone()).await.unwrap();

    let valid = lap(2, 71_000);
    let too_fast = lap(3, 39_000);
    let mut unknown = lap(4, 72_000);
    unknown.driver_id = "drv-99".into();
    let valid_after_errors = lap(5, 73_000);

    let results = svc
        .sync_batch(vec![
            valid.clone(),
            already.clone(),
            too_fast.clone(),
            unknown.clone(),
            valid_after_errors.clone(),
        ])
        .await
        .unwrap();

    let statuses: Vec<_> = results.iter().map(|r| (r.id, r.status.clone())).collect();
    assert_eq!(
        statuses,
        vec![
            (valid.id, BatchStatus::Accepted),
            (already.id, BatchStatus::Duplicate),
            (too_fast.id, BatchStatus::Rejected { reason: "lap_too_fast" }),
            (unknown.id, BatchStatus::Rejected { reason: "unknown_driver" }),
            (valid_after_errors.id, BatchStatus::Accepted),
        ]
    );
    assert_eq!(repo.len(), 3);
}

#[tokio::test]
async fn sending_the_same_batch_twice_creates_no_duplicates() {
    let (repo, svc) = setup();
    let batch = vec![lap(1, 70_000), lap(2, 71_000), lap(3, 72_000)];

    svc.sync_batch(batch.clone()).await.unwrap();
    let second = svc.sync_batch(batch).await.unwrap();

    assert!(second.iter().all(|r| r.status == BatchStatus::Duplicate));
    assert_eq!(repo.len(), 3);
}

#[tokio::test]
async fn batch_size_must_be_between_1_and_500() {
    let (_, svc) = setup();
    assert_eq!(
        svc.sync_batch(vec![]).await.unwrap_err(),
        DomainError::InvalidBatchSize { size: 0 }
    );

    let too_many: Vec<_> = (0..=MAX_BATCH_SIZE).map(|_| lap(1, 70_000)).collect();
    assert_eq!(
        svc.sync_batch(too_many).await.unwrap_err(),
        DomainError::InvalidBatchSize { size: 501 }
    );

    let exactly_max: Vec<_> = (0..MAX_BATCH_SIZE).map(|_| lap(1, 70_000)).collect();
    assert_eq!(svc.sync_batch(exactly_max).await.unwrap().len(), MAX_BATCH_SIZE);
}

// ---------- clasificación ----------

#[tokio::test]
async fn leaderboard_uses_only_the_best_lap_of_each_driver() {
    let (_, svc) = setup();
    for l in [lap(1, 80_000), lap(1, 75_000), lap(2, 78_000), lap(2, 90_000)] {
        svc.register_lap(l).await.unwrap();
    }

    let board = svc.leaderboard("trk-costa", None).await.unwrap();
    let rows: Vec<_> = board
        .entries
        .iter()
        .map(|e| (e.position, e.driver_id.as_str(), e.best_lap_ms, e.points))
        .collect();
    assert_eq!(
        rows,
        vec![(1, "drv-01", 75_000, 25), (2, "drv-02", 78_000, 18)]
    );
}

#[tokio::test]
async fn ties_are_broken_by_older_recorded_at_then_by_id() {
    let (_, svc) = setup();
    let mut later = lap(1, 70_000);
    later.recorded_at = t0() + TimeDelta::seconds(10);
    let earlier = lap(2, 70_000); // recorded_at = t0

    let mut tie_a = lap(3, 71_000);
    let mut tie_b = lap(4, 71_000);
    tie_a.id = Uuid::from_u128(1);
    tie_b.id = Uuid::from_u128(2);

    for l in [later, earlier, tie_b, tie_a] {
        svc.register_lap(l).await.unwrap();
    }

    let board = svc.leaderboard("trk-costa", None).await.unwrap();
    let order: Vec<_> = board.entries.iter().map(|e| e.driver_id.as_str()).collect();
    assert_eq!(order, vec!["drv-02", "drv-01", "drv-03", "drv-04"]);
}

#[tokio::test]
async fn points_follow_the_table_and_11th_place_gets_zero() {
    let (_, svc) = setup();
    for driver in 1..=12 {
        svc.register_lap(lap(driver, 60_000 + i64::from(driver) * 100))
            .await
            .unwrap();
    }

    let board = svc.leaderboard("trk-costa", None).await.unwrap();
    let points: Vec<u32> = board.entries.iter().map(|e| e.points).collect();
    assert_eq!(points, vec![25, 18, 15, 12, 10, 8, 6, 4, 2, 1, 0, 0]);
    assert_eq!(board.entries[10].position, 11);
    assert_eq!(board.entries[10].driver_id, "drv-11");
}

#[tokio::test]
async fn leaderboard_reports_no_changes_when_nothing_new_arrived() {
    let (_, svc) = setup();
    svc.register_lap(lap(1, 70_000)).await.unwrap();

    let first = svc.leaderboard("trk-costa", None).await.unwrap();
    assert!(first.changed);
    assert!(first.server_time < Utc::now() - TimeDelta::seconds(4));

    // La vuelta llegó hace menos de 5 s, así que sigue dentro del margen.
    let within_margin = svc
        .leaderboard("trk-costa", Some(first.server_time))
        .await
        .unwrap();
    assert!(within_margin.changed);
    assert_eq!(within_margin.entries.len(), 1);

    let later = svc
        .leaderboard("trk-costa", Some(Utc::now() + TimeDelta::seconds(1)))
        .await
        .unwrap();
    assert!(!later.changed);
    assert!(later.entries.is_empty());
}

#[tokio::test]
async fn a_new_lap_returns_the_full_leaderboard_not_just_the_changed_row() {
    let (_, svc) = setup();
    svc.register_lap(lap(1, 70_000)).await.unwrap();
    svc.register_lap(lap(2, 71_000)).await.unwrap();
    let since = Utc::now();

    svc.register_lap(lap(3, 65_000)).await.unwrap();
    let board = svc.leaderboard("trk-costa", Some(since)).await.unwrap();

    assert!(board.changed);
    let rows: Vec<_> = board
        .entries
        .iter()
        .map(|e| (e.driver_id.as_str(), e.points))
        .collect();
    assert_eq!(rows, vec![("drv-03", 25), ("drv-01", 18), ("drv-02", 15)]);
}

#[tokio::test]
async fn leaderboard_of_unknown_track_is_an_error() {
    let (_, svc) = setup();
    assert_eq!(
        svc.leaderboard("trk-luna", None).await.unwrap_err().code(),
        "unknown_track"
    );
}
