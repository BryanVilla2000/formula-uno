import 'models.dart';

/// Puntos por posición; del 11.º en adelante, 0. Es la misma tabla que el
/// backend: se repite aquí solo para estimar la clasificación provisional.
const pointsByPosition = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

int pointsFor(int position) =>
    position >= 1 && position <= pointsByPosition.length
        ? pointsByPosition[position - 1]
        : 0;

/// Combina la última clasificación del servidor con las vueltas locales.
///
/// El servidor es la fuente de verdad, pero la pantalla no puede esperar a la
/// red: las vueltas que aún no se enviaron se mezclan como provisionales. Las
/// vueltas ya sincronizadas también se incluyen por si la clasificación
/// descargada es anterior a ellas. Las rechazadas no cuentan.
List<LeaderboardRow> mergeLeaderboard(
  List<StandingEntry> server,
  List<LocalLap> local,
) {
  final best = <String, _Best>{};
  for (final e in server) {
    best[e.driverId] = _Best(e.bestLapMs, false, e.position, null, '');
  }
  for (final lap in local) {
    if (lap.status == SyncStatus.rejected) continue;
    final current = best[lap.driverId];
    if (current == null || lap.lapMs < current.lapMs) {
      best[lap.driverId] = _Best(
        lap.lapMs,
        lap.status == SyncStatus.pending,
        null,
        lap.recordedAt,
        lap.id,
      );
    }
  }

  // Mismo criterio que el servidor: tiempo y, en empate, la vuelta más antigua.
  // A las filas del servidor no les llega recorded_at, así que en empate
  // conservan su posición por delante de las locales.
  final ordered = best.entries.toList()
    ..sort((a, b) {
      final byTime = a.value.lapMs.compareTo(b.value.lapMs);
      if (byTime != 0) return byTime;
      final pa = a.value.serverPosition, pb = b.value.serverPosition;
      if (pa != null || pb != null) {
        return (pa ?? 1 << 30).compareTo(pb ?? 1 << 30);
      }
      final byDate = a.value.recordedAt!.compareTo(b.value.recordedAt!);
      return byDate != 0 ? byDate : a.value.lapId.compareTo(b.value.lapId);
    });

  return [
    for (var i = 0; i < ordered.length; i++)
      LeaderboardRow(
        position: i + 1,
        driverId: ordered[i].key,
        bestLapMs: ordered[i].value.lapMs,
        points: pointsFor(i + 1),
        provisional: ordered[i].value.provisional,
      ),
  ];
}

class _Best {
  _Best(this.lapMs, this.provisional, this.serverPosition, this.recordedAt,
      this.lapId);

  final int lapMs;
  final bool provisional;
  final int? serverPosition;
  final DateTime? recordedAt;
  final String lapId;
}
