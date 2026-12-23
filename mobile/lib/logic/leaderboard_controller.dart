import 'package:flutter/foundation.dart';

import '../data/catalog.dart' as catalog;
import '../data/lap_store.dart';
import 'leaderboard_merger.dart';
import 'models.dart';
import 'sync_service.dart';

/// Estado de la pantalla de clasificación. Lee siempre de SQLite: la red solo
/// interviene cuando el usuario pulsa "Sincronizar".
class LeaderboardController extends ChangeNotifier {
  LeaderboardController(this._store, this._sync);

  final LapStore _store;
  final SyncService _sync;

  String trackId = catalog.tracks.first.id;
  List<LeaderboardRow> rows = const [];
  List<LocalLap> rejectedLaps = const [];
  int pendingCount = 0;
  DateTime? lastSyncAt;
  bool syncing = false;
  String? message;

  /// La pantalla pide el catálogo aquí: el borde no lee el modelo directamente.
  List<catalog.Track> get tracks => catalog.tracks;
  String driverName(String id) => catalog.driverName(id);

  Future<void> selectTrack(String id) async {
    trackId = id;
    await refresh();
  }

  Future<void> refresh() async {
    final standings = await _store.cachedStandings(trackId);
    final local = await _store.lapsForTrack(trackId);
    rows = mergeLeaderboard(standings, local);
    rejectedLaps =
        local.where((l) => l.status == SyncStatus.rejected).toList();
    pendingCount = await _store.pendingCount();
    lastSyncAt = await _store.lastSyncAt();
    notifyListeners();
  }

  Future<void> sync() async {
    if (syncing) return;
    syncing = true;
    message = null;
    notifyListeners();
    try {
      final report = await _sync.sync();
      message = report.message;
    } finally {
      syncing = false;
      await refresh();
    }
  }
}
