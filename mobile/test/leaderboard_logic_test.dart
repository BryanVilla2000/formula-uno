import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:funo_mobile/logic/lap_simulator.dart';
import 'package:funo_mobile/logic/leaderboard_merger.dart';
import 'package:funo_mobile/logic/models.dart';

LocalLap lap(String id, String driver, int ms,
        {SyncStatus status = SyncStatus.pending, int minute = 0}) =>
    LocalLap(
      id: id,
      driverId: driver,
      trackId: 'trk-costa',
      lapMs: ms,
      recordedAt: DateTime.utc(2026, 1, 1, 10, minute),
      status: status,
    );

void main() {
  group('mergeLeaderboard', () {
    test('sin servidor, las vueltas pendientes forman una clasificación provisional',
        () {
      final rows = mergeLeaderboard([], [
        lap('1', 'drv-01', 72000),
        lap('2', 'drv-02', 70000),
        lap('3', 'drv-01', 69000),
      ]);
      expect(rows.map((r) => (r.driverId, r.bestLapMs, r.points, r.provisional)),
          [('drv-01', 69000, 25, true), ('drv-02', 70000, 18, true)]);
    });

    test('una pendiente más rápida reemplaza la fila del servidor y recalcula puntos',
        () {
      const server = [
        StandingEntry(position: 1, driverId: 'drv-01', bestLapMs: 70000, points: 25),
        StandingEntry(position: 2, driverId: 'drv-02', bestLapMs: 71000, points: 18),
      ];
      final rows = mergeLeaderboard(server, [lap('x', 'drv-02', 65000)]);
      expect(rows.map((r) => (r.driverId, r.position, r.points, r.provisional)),
          [('drv-02', 1, 25, true), ('drv-01', 2, 18, false)]);
    });

    test('una pendiente más lenta no cambia la fila del servidor', () {
      const server = [
        StandingEntry(position: 1, driverId: 'drv-01', bestLapMs: 70000, points: 25),
      ];
      final rows = mergeLeaderboard(server, [lap('x', 'drv-01', 80000)]);
      expect(rows.single.provisional, isFalse);
      expect(rows.single.bestLapMs, 70000);
    });

    test('las rechazadas no cuentan y las sincronizadas no son provisionales', () {
      final rows = mergeLeaderboard([], [
        lap('r', 'drv-01', 41000, status: SyncStatus.rejected),
        lap('s', 'drv-02', 70000, status: SyncStatus.synced),
      ]);
      expect(rows.single.driverId, 'drv-02');
      expect(rows.single.provisional, isFalse);
    });

    test('del 11.º en adelante no hay puntos', () {
      final local = [
        for (var i = 1; i <= 12; i++)
          lap('$i', 'drv-${i.toString().padLeft(2, '0')}', 60000 + i * 100),
      ];
      expect(mergeLeaderboard([], local).map((r) => r.points),
          [25, 18, 15, 12, 10, 8, 6, 4, 2, 1, 0, 0]);
    });

    test('empate entre locales: gana la vuelta registrada antes', () {
      final rows = mergeLeaderboard([], [
        lap('b', 'drv-02', 70000, minute: 5),
        lap('a', 'drv-01', 70000, minute: 1),
      ]);
      expect(rows.map((r) => r.driverId), ['drv-01', 'drv-02']);
    });
  });

  group('LapSimulator', () {
    test('los tiempos están entre 60 000 y 95 000 ms', () {
      final sim = LapSimulator(random: Random(42));
      final times = [for (var i = 0; i < 2000; i++) sim.nextLapMs()];
      expect(times.every((t) => t >= 60000 && t <= 95000), isTrue);
    });

    test('el cronómetro acelerado llega al tiempo final a los 8 s reales', () {
      expect(LapSimulator.displayedMs(Duration.zero, 80000), 0);
      expect(LapSimulator.displayedMs(const Duration(seconds: 4), 80000), 40000);
      expect(LapSimulator.displayedMs(const Duration(seconds: 9), 80000), 80000);
    });
  });
}
