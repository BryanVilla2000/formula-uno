import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:funo_mobile/data/api_client.dart';
import 'package:funo_mobile/data/catalog.dart';
import 'package:funo_mobile/data/lap_store.dart';
import 'package:funo_mobile/data/local_database.dart';
import 'package:funo_mobile/logic/lap_simulator.dart';
import 'package:funo_mobile/logic/leaderboard_controller.dart';
import 'package:funo_mobile/logic/models.dart';
import 'package:funo_mobile/logic/simulation_controller.dart';
import 'package:funo_mobile/logic/sync_service.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Prueba de extremo a extremo contra la API real. Solo se ejecuta si se indica
/// su URL (con `docker compose up` en marcha):
///
///     E2E_API_URL=http://localhost:8080 flutter test test/e2e_offline_sync_test.dart
///
/// Reproduce los criterios de aceptación con el código real de la app (sin la
/// interfaz): registrar 3 vueltas sin red, "cerrar y reabrir" la app (cerrar y
/// reabrir el archivo SQLite), verlas en la clasificación y sincronizarlas.
void main() {
  final apiUrl = Platform.environment['E2E_API_URL'];
  sqfliteFfiInit();

  test('3 vueltas sin red → reabrir → sincronizar → aparecen en el servidor',
      () async {
    final dir = await Directory.systemTemp.createTemp('funo_e2e');
    final dbPath = '${dir.path}/funo.db';
    const trackId = 'trk-bahia';
    final driverIds = ['drv-05', 'drv-06', 'drv-07'];

    // Sin red: un puerto donde no escucha nadie.
    final offlineApi = ApiClient(http.Client(), Uri.parse('http://127.0.0.1:9'));
    final realApi = ApiClient(http.Client(), Uri.parse(apiUrl!));
    SyncService syncWith(LapStore store, ApiClient api) =>
        SyncService(store, api, trackIds: [for (final t in tracks) t.id]);

    // ---- 1. Modo avión: registrar 3 vueltas con el simulador real ----
    var db = await LocalDatabase.open(databaseFactoryFfi, dbPath);
    var store = LapStore(db);
    final sim = SimulationController(store,
        simulator: LapSimulator(random: Random(DateTime.now().microsecond)));
    sim.selectTrack(trackId);
    final recorded = <int>[];
    for (final driver in driverIds) {
      sim.selectDriver(driver);
      sim.startLap();
      expect(sim.running, isTrue);
      while (sim.running) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(sim.error, isNull);
      recorded.add(sim.lastLapMs!);
    }
    sim.dispose();
    expect(await store.pendingCount(), 3);

    // Intentar sincronizar sin red no pierde ni cambia nada.
    final failed = await syncWith(store, offlineApi).sync();
    expect(failed.ok, isFalse);
    expect(await store.pendingCount(), 3);

    // ---- 2. Cerrar y volver a abrir la app ----
    await db.close();
    db = await LocalDatabase.open(databaseFactoryFfi, dbPath);
    store = LapStore(db);

    final board = LeaderboardController(store, syncWith(store, offlineApi));
    await board.selectTrack(trackId);
    expect(board.pendingCount, 3);
    expect(board.rows.where((r) => driverIds.contains(r.driverId)).length, 3);
    expect(board.rows.every((r) => r.provisional), isTrue);

    // ---- 3. Vuelve la conexión: Sincronizar ----
    final online = LeaderboardController(store, syncWith(store, realApi));
    await online.selectTrack(trackId);
    await online.sync();
    expect(online.pendingCount, 0, reason: online.message);
    final laps = await store.lapsForTrack(trackId);
    expect(laps.map((l) => l.status), everyElement(SyncStatus.synced));
    expect(online.lastSyncAt, isNotNull);

    // ---- 4. Las 3 vueltas están en GET /leaderboard ----
    final res = await http.get(
        Uri.parse('$apiUrl/leaderboard').replace(queryParameters: {'track_id': trackId}));
    final entries = (jsonDecode(res.body)['entries'] as List).cast<Map>();
    for (var i = 0; i < driverIds.length; i++) {
      final row = entries.firstWhere((e) => e['driver_id'] == driverIds[i]);
      expect(row['best_lap_ms'] as int, lessThanOrEqualTo(recorded[i]));
    }

    // Sincronizar otra vez no reenvía nada (no hay pendientes ni duplicados).
    final again = await syncWith(store, realApi).sync();
    expect(again.accepted + again.duplicates + again.rejected, 0);

    await db.close();
    await dir.delete(recursive: true);
  }, skip: apiUrl == null ? 'Define E2E_API_URL para ejecutarla' : false,
      timeout: const Timeout(Duration(minutes: 2)));
}
