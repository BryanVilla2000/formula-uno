import '../data/api_client.dart';
import '../data/lap_store.dart';
import 'models.dart';

/// Resultado de una sincronización, listo para mostrarlo.
class SyncReport {
  const SyncReport({
    required this.ok,
    required this.message,
    this.accepted = 0,
    this.duplicates = 0,
    this.rejected = 0,
  });

  final bool ok;
  final String message;
  final int accepted;
  final int duplicates;
  final int rejected;
}

/// Envía las vueltas pendientes y descarga las clasificaciones.
///
/// Reintentar siempre es seguro: cada vuelta lleva su UUID y el servidor
/// responde `duplicate` si ya la tenía, así que un corte a mitad no duplica nada.
class SyncService {
  SyncService(
    this._store,
    this._api, {
    required this.trackIds,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Máximo que acepta `POST /sync/batch`.
  static const maxBatchSize = 500;

  final LapStore _store;
  final ApiClient _api;
  final List<String> trackIds;
  final DateTime Function() _clock;

  Future<SyncReport> sync() async {
    var accepted = 0, duplicates = 0, rejected = 0;
    try {
      final pending = await _store.pendingLaps();
      for (var i = 0; i < pending.length; i += maxBatchSize) {
        final end = (i + maxBatchSize).clamp(0, pending.length);
        final results = await _api.syncBatch(pending.sublist(i, end));
        // Se guarda lote a lote: si el siguiente falla, lo ya confirmado no
        // vuelve a quedar pendiente.
        await _store.applyBatchResults(results);
        for (final r in results) {
          switch (r.status) {
            case BatchStatus.accepted:
              accepted++;
            case BatchStatus.duplicate:
              duplicates++;
            case BatchStatus.rejected:
              rejected++;
          }
        }
      }

      for (final trackId in trackIds) {
        final since = await _store.serverTime(trackId);
        final snapshot = await _api.fetchLeaderboard(trackId, since);
        await _store.saveLeaderboard(snapshot, _clock());
      }
    } on ApiException catch (e) {
      final sent = accepted + duplicates + rejected;
      final prefix = e.network
          ? 'No se pudo sincronizar: sin conexión.'
          : 'No se pudo sincronizar: ${e.message}';
      return SyncReport(
        ok: false,
        message: sent == 0
            ? '$prefix Las vueltas siguen pendientes; puedes reintentar.'
            : '$prefix Se confirmaron $sent vueltas; el resto sigue pendiente.',
        accepted: accepted,
        duplicates: duplicates,
        rejected: rejected,
      );
    }

    final total = accepted + duplicates + rejected;
    return SyncReport(
      ok: true,
      message: total == 0
          ? 'Clasificación actualizada. No había vueltas pendientes.'
          : 'Sincronizado: $accepted nuevas, $duplicates ya enviadas, '
              '$rejected rechazadas.',
      accepted: accepted,
      duplicates: duplicates,
      rejected: rejected,
    );
  }
}
