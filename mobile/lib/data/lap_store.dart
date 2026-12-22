import 'package:sqflite/sqflite.dart';

import '../logic/models.dart';

/// Acceso a SQLite. Es el único sitio de la app que escribe SQL.
class LapStore {
  LapStore(this._db);

  final Database _db;

  // ---------- vueltas ----------

  Future<void> insertLap(LocalLap lap) {
    return _db.insert('laps', {
      'id': lap.id,
      'driver_id': lap.driverId,
      'track_id': lap.trackId,
      'lap_ms': lap.lapMs,
      'recorded_at': lap.recordedAt.toUtc().toIso8601String(),
      'sync_status': lap.status.name,
      'reject_reason': lap.rejectReason,
    });
  }

  Future<List<LocalLap>> pendingLaps() => _laps(
        where: 'sync_status = ?',
        args: [SyncStatus.pending.name],
      );

  Future<List<LocalLap>> lapsForTrack(String trackId) =>
      _laps(where: 'track_id = ?', args: [trackId]);

  Future<List<LocalLap>> allLaps() => _laps();

  Future<int> pendingCount() async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM laps WHERE sync_status = ?',
      [SyncStatus.pending.name],
    );
    return rows.first['n'] as int;
  }

  /// Aplica la respuesta de un lote en una sola transacción: o se marcan todas
  /// las vueltas del lote o ninguna.
  Future<void> applyBatchResults(List<BatchResult> results) {
    return _db.transaction((txn) async {
      for (final r in results) {
        final rejected = r.status == BatchStatus.rejected;
        await txn.update(
          'laps',
          {
            'sync_status':
                rejected ? SyncStatus.rejected.name : SyncStatus.synced.name,
            'reject_reason': rejected ? r.reason : null,
          },
          where: 'id = ?',
          whereArgs: [r.id],
        );
      }
    });
  }

  Future<List<LocalLap>> _laps({String? where, List<Object?>? args}) async {
    final rows = await _db.query(
      'laps',
      where: where,
      whereArgs: args,
      orderBy: 'recorded_at',
    );
    return rows
        .map((r) => LocalLap(
              id: r['id'] as String,
              driverId: r['driver_id'] as String,
              trackId: r['track_id'] as String,
              lapMs: r['lap_ms'] as int,
              recordedAt: DateTime.parse(r['recorded_at'] as String),
              status: SyncStatus.parse(r['sync_status'] as String),
              rejectReason: r['reject_reason'] as String?,
            ))
        .toList();
  }

  // ---------- clasificación descargada ----------

  /// Guarda la clasificación y el nuevo `server_time` en la misma transacción,
  /// para que nunca quede un `server_time` nuevo con una tabla vieja (eso
  /// haría que el siguiente `updated_after` se saltara cambios).
  Future<void> saveLeaderboard(LeaderboardSnapshot snapshot, DateTime syncedAt) {
    return _db.transaction((txn) async {
      if (snapshot.changed) {
        await txn.delete(
          'leaderboard_cache',
          where: 'track_id = ?',
          whereArgs: [snapshot.trackId],
        );
        for (final e in snapshot.entries) {
          await txn.insert('leaderboard_cache', {
            'track_id': snapshot.trackId,
            'position': e.position,
            'driver_id': e.driverId,
            'best_lap_ms': e.bestLapMs,
            'points': e.points,
          });
        }
      }
      await txn.insert(
        'sync_state',
        {
          'track_id': snapshot.trackId,
          'server_time': snapshot.serverTime.toUtc().toIso8601String(),
          'synced_at': syncedAt.toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<List<StandingEntry>> cachedStandings(String trackId) async {
    final rows = await _db.query(
      'leaderboard_cache',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'position',
    );
    return rows
        .map((r) => StandingEntry(
              position: r['position'] as int,
              driverId: r['driver_id'] as String,
              bestLapMs: r['best_lap_ms'] as int,
              points: r['points'] as int,
            ))
        .toList();
  }

  Future<DateTime?> serverTime(String trackId) async {
    final rows = await _db.query(
      'sync_state',
      columns: ['server_time'],
      where: 'track_id = ?',
      whereArgs: [trackId],
    );
    return rows.isEmpty
        ? null
        : DateTime.parse(rows.first['server_time'] as String);
  }

  Future<DateTime?> lastSyncAt() async {
    final rows =
        await _db.rawQuery('SELECT MAX(synced_at) AS t FROM sync_state');
    final value = rows.first['t'] as String?;
    return value == null ? null : DateTime.parse(value);
  }
}
