import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funo_mobile/data/api_client.dart';
import 'package:funo_mobile/data/lap_store.dart';
import 'package:funo_mobile/data/local_database.dart';
import 'package:funo_mobile/logic/models.dart';
import 'package:funo_mobile/logic/sync_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Pruebas de la sincronización con SQLite real (en memoria) y un servidor
/// HTTP simulado con `MockClient`.
void main() {
  sqfliteFfiInit();

  late LapStore store;
  final serverTime = DateTime.utc(2026, 1, 1, 12);
  final trackIds = ['trk-costa'];

  setUp(() async {
    store = LapStore(
        await LocalDatabase.open(databaseFactoryFfi, inMemoryDatabasePath));
  });

  Future<void> addPending(String id, int lapMs, {String driver = 'drv-01'}) {
    return store.insertLap(LocalLap(
      id: id,
      driverId: driver,
      trackId: 'trk-costa',
      lapMs: lapMs,
      recordedAt: DateTime.utc(2026, 1, 1, 11),
    ));
  }

  /// Servidor falso: acepta todo salvo lo que diga [rejectIds], recuerda los
  /// ids ya vistos (para responder `duplicate`) y cuenta las peticiones.
  ({MockClient client, List<http.Request> requests}) fakeServer({
    Set<String> rejectIds = const {},
  }) {
    final seen = <String>{};
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/sync/batch') {
        final laps = (jsonDecode(request.body)['laps'] as List).cast<Map>();
        return http.Response(
          jsonEncode({
            'results': [
              for (final l in laps)
                if (rejectIds.contains(l['id']))
                  {'id': l['id'], 'status': 'rejected', 'reason': 'lap_too_fast'}
                else
                  {
                    'id': l['id'],
                    'status': seen.add(l['id'] as String) ? 'accepted' : 'duplicate',
                  },
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/leaderboard') {
        return http.Response(
          jsonEncode({
            'track_id': request.url.queryParameters['track_id'],
            'changed': true,
            'server_time': serverTime.toIso8601String(),
            'entries': [
              {'position': 1, 'driver_id': 'drv-01', 'best_lap_ms': 70000, 'points': 25},
            ],
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });
    return (client: client, requests: requests);
  }

  SyncService service(http.Client client) => SyncService(
        store,
        ApiClient(client, Uri.parse('http://test')),
        trackIds: trackIds,
        clock: () => DateTime.utc(2026, 1, 1, 12, 30),
      );

  test('éxito: las pendientes quedan synced y se guarda la clasificación', () async {
    await addPending('a', 70000);
    await addPending('b', 71000, driver: 'drv-02');
    await addPending('c', 72000, driver: 'drv-03');
    final server = fakeServer();

    final report = await service(server.client).sync();

    expect(report.ok, isTrue);
    expect(report.accepted, 3);
    expect(await store.pendingCount(), 0);
    expect((await store.allLaps()).map((l) => l.status),
        everyElement(SyncStatus.synced));
    expect((await store.cachedStandings('trk-costa')).single.driverId, 'drv-01');
    expect(await store.serverTime('trk-costa'), serverTime);
    expect(await store.lastSyncAt(), DateTime.utc(2026, 1, 1, 12, 30));
  });

  test('envía el server_time guardado como updated_after en la siguiente vez', () async {
    final server = fakeServer();
    await service(server.client).sync();
    await service(server.client).sync();

    final leaderboardCalls =
        server.requests.where((r) => r.url.path == '/leaderboard').toList();
    expect(leaderboardCalls.first.url.queryParameters.containsKey('updated_after'),
        isFalse);
    expect(DateTime.parse(leaderboardCalls.last.url.queryParameters['updated_after']!),
        serverTime);
  });

  test('rechazo parcial: la rechazada guarda el motivo y las demás se sincronizan',
      () async {
    await addPending('ok-1', 70000);
    await addPending('bad', 41000, driver: 'drv-02');
    await addPending('ok-2', 72000, driver: 'drv-03');

    final report = await service(fakeServer(rejectIds: {'bad'}).client).sync();

    expect(report.ok, isTrue);
    expect(report.accepted, 2);
    expect(report.rejected, 1);
    final byId = {for (final l in await store.allLaps()) l.id: l};
    expect(byId['ok-1']!.status, SyncStatus.synced);
    expect(byId['ok-2']!.status, SyncStatus.synced);
    expect(byId['bad']!.status, SyncStatus.rejected);
    expect(byId['bad']!.rejectReason, 'lap_too_fast');
  });

  test('fallo de red: todo sigue pending y el reintento no duplica', () async {
    await addPending('a', 70000);
    await addPending('b', 71000, driver: 'drv-02');

    final offline = MockClient((_) async =>
        throw const SocketException('Network is unreachable'));
    final failed = await service(offline).sync();

    expect(failed.ok, isFalse);
    expect(failed.message, contains('sin conexión'));
    expect(await store.pendingCount(), 2);
    expect(await store.serverTime('trk-costa'), isNull);

    final server = fakeServer();
    final retry = await service(server.client).sync();
    expect(retry.ok, isTrue);
    expect(retry.accepted, 2);
    expect(await store.pendingCount(), 0);
    expect((await store.allLaps()).length, 2);

    // Un tercer intento ya no tiene nada pendiente que enviar.
    final again = await service(server.client).sync();
    expect(again.accepted + again.duplicates, 0);
  });

  test('si el servidor ya tenía la vuelta (respuesta perdida), cuenta como synced',
      () async {
    await addPending('a', 70000);
    final server = fakeServer();
    // Simula que el servidor guardó 'a' pero la respuesta nunca llegó.
    await ApiClient(server.client, Uri.parse('http://test'))
        .syncBatch(await store.pendingLaps());

    final report = await service(server.client).sync();
    expect(report.duplicates, 1);
    expect(await store.pendingCount(), 0);
  });

  test('error del servidor (500): las vueltas siguen pending', () async {
    await addPending('a', 70000);
    final broken = MockClient((_) async => http.Response(
        jsonEncode({
          'error': {'code': 'internal_error', 'message': 'internal storage error'}
        }),
        500));

    final report = await service(broken).sync();

    expect(report.ok, isFalse);
    expect(report.message, contains('500'));
    expect(await store.pendingCount(), 1);
  });

  test('envía en lotes de 500 como máximo', () async {
    for (var i = 0; i < 1001; i++) {
      await addPending('lap-$i', 70000 + i, driver: 'drv-${(i % 12 + 1).toString().padLeft(2, '0')}');
    }
    final server = fakeServer();

    final report = await service(server.client).sync();

    final sizes = server.requests
        .where((r) => r.url.path == '/sync/batch')
        .map((r) => (jsonDecode(r.body)['laps'] as List).length)
        .toList();
    expect(sizes, [500, 500, 1]);
    expect(report.accepted, 1001);
    expect(await store.pendingCount(), 0);
  });
}
