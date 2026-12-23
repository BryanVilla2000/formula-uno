import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/catalog.dart' as catalog;
import '../data/lap_store.dart';
import 'lap_simulator.dart';
import 'models.dart';

/// Estado de la pantalla de simulación. La vuelta se guarda en SQLite en cuanto
/// termina, sin mirar si hay red: la sincronización es un paso aparte.
class SimulationController extends ChangeNotifier {
  SimulationController(
    this._store, {
    LapSimulator? simulator,
    this.onLapRecorded,
  }) : _simulator = simulator ?? LapSimulator();

  final LapStore _store;
  final LapSimulator _simulator;
  final VoidCallback? onLapRecorded;
  final _uuid = const Uuid();

  String driverId = catalog.drivers.first.id;
  String trackId = catalog.tracks.first.id;
  bool running = false;
  int displayedMs = 0;
  int? lastLapMs;
  String? error;

  Timer? _ticker;

  /// La pantalla pide el catálogo aquí: el borde no lee el modelo directamente.
  List<catalog.Driver> get drivers => catalog.drivers;
  List<catalog.Track> get tracks => catalog.tracks;

  void selectDriver(String id) {
    driverId = id;
    notifyListeners();
  }

  void selectTrack(String id) {
    trackId = id;
    notifyListeners();
  }

  void startLap() {
    if (running) return;
    final target = _simulator.nextLapMs();
    final stopwatch = Stopwatch()..start();
    running = true;
    error = null;
    displayedMs = 0;
    notifyListeners();

    _ticker = Timer.periodic(const Duration(milliseconds: 40), (timer) {
      displayedMs = LapSimulator.displayedMs(stopwatch.elapsed, target);
      if (stopwatch.elapsed >= LapSimulator.realDuration) {
        timer.cancel();
        _finish(target);
      }
      notifyListeners();
    });
  }

  Future<void> _finish(int lapMs) async {
    try {
      await _store.insertLap(LocalLap(
        id: _uuid.v4(),
        driverId: driverId,
        trackId: trackId,
        lapMs: lapMs,
        recordedAt: DateTime.now().toUtc(),
      ));
      lastLapMs = lapMs;
      onLapRecorded?.call();
    } catch (e) {
      error = 'No se pudo guardar la vuelta: $e';
    } finally {
      running = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
