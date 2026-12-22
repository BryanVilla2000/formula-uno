import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'config.dart';
import 'data/api_client.dart';
import 'data/catalog.dart';
import 'data/lap_store.dart';
import 'data/local_database.dart';
import 'logic/leaderboard_controller.dart';
import 'logic/simulation_controller.dart';
import 'logic/sync_service.dart';
import 'ui/app.dart';

const carModelAsset = 'assets/models/car.glb';

/// Solo conecta las piezas: datos → lógica → interfaz.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // En el navegador SQLite es WebAssembly y guarda en IndexedDB. Va sin worker
  // para no depender de funciones que Safari limita en HTTP sin cifrar.
  final db = kIsWeb
      ? await LocalDatabase.open(databaseFactoryFfiWebNoWebWorker, 'funo.db')
      : await LocalDatabase.open(
          databaseFactory,
          p.join(await getDatabasesPath(), 'funo.db'),
        );
  final store = LapStore(db);
  final api = ApiClient(http.Client(), Uri.parse(apiUrl));
  final sync = SyncService(
    store,
    api,
    trackIds: [for (final t in tracks) t.id],
  );

  final leaderboard = LeaderboardController(store, sync);
  final simulation = SimulationController(
    store,
    onLapRecorded: leaderboard.refresh,
  );
  await leaderboard.refresh();

  runApp(FunoApp(
    simulation: simulation,
    leaderboard: leaderboard,
    modelAvailable: await _assetExists(carModelAsset),
  ));
}

/// Si el modelo falta en el paquete, la app muestra una imagen fija en su lugar.
Future<bool> _assetExists(String path) async {
  try {
    await rootBundle.load(path);
    return true;
  } catch (_) {
    return false;
  }
}
