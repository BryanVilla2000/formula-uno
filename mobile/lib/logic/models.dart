/// Tipos que comparten la lógica, el acceso a datos y la interfaz.
/// No dependen de Flutter, de SQLite ni de HTTP.
library;

enum SyncStatus {
  pending,
  synced,
  rejected;

  static SyncStatus parse(String value) =>
      SyncStatus.values.firstWhere((s) => s.name == value);
}

/// Una vuelta guardada en el teléfono.
class LocalLap {
  const LocalLap({
    required this.id,
    required this.driverId,
    required this.trackId,
    required this.lapMs,
    required this.recordedAt,
    this.status = SyncStatus.pending,
    this.rejectReason,
  });

  final String id;
  final String driverId;
  final String trackId;
  final int lapMs;

  /// Siempre en UTC: es lo que se envía al servidor.
  final DateTime recordedAt;
  final SyncStatus status;
  final String? rejectReason;
}

/// Una fila de la clasificación tal como la calcula el servidor.
class StandingEntry {
  const StandingEntry({
    required this.position,
    required this.driverId,
    required this.bestLapMs,
    required this.points,
  });

  final int position;
  final String driverId;
  final int bestLapMs;
  final int points;
}

/// Respuesta de `GET /leaderboard`.
class LeaderboardSnapshot {
  const LeaderboardSnapshot({
    required this.trackId,
    required this.changed,
    required this.serverTime,
    required this.entries,
  });

  final String trackId;
  final bool changed;
  final DateTime serverTime;
  final List<StandingEntry> entries;
}

enum BatchStatus { accepted, duplicate, rejected }

/// Resultado de una vuelta dentro de `POST /sync/batch`.
class BatchResult {
  const BatchResult({required this.id, required this.status, this.reason});

  final String id;
  final BatchStatus status;
  final String? reason;
}

/// Fila que muestra la pantalla: puede venir del servidor o de una vuelta local
/// todavía no confirmada (provisional).
class LeaderboardRow {
  const LeaderboardRow({
    required this.position,
    required this.driverId,
    required this.bestLapMs,
    required this.points,
    required this.provisional,
  });

  final int position;
  final String driverId;
  final int bestLapMs;
  final int points;
  final bool provisional;
}
