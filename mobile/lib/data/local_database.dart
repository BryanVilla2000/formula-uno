import 'package:sqflite/sqflite.dart';

/// Abre (y crea la primera vez) la base SQLite de la app.
///
/// Recibe la `DatabaseFactory` para que las pruebas usen SQLite en memoria con
/// la misma estructura que el teléfono.
class LocalDatabase {
  static const _version = 1;

  static Future<Database> open(DatabaseFactory factory, String path) {
    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _version,
        onCreate: _create,
        // Cada base en memoria debe ser independiente (pruebas).
        singleInstance: path != inMemoryDatabasePath,
      ),
    );
  }

  static Future<void> _create(Database db, int version) async {
    final batch = db.batch();
    // Toda vuelta nace aquí como 'pending', haya o no red. El id (UUID) se
    // genera en el teléfono y es lo que evita duplicados al reintentar.
    batch.execute('''
      CREATE TABLE laps (
        id            TEXT PRIMARY KEY,
        driver_id     TEXT    NOT NULL,
        track_id      TEXT    NOT NULL,
        lap_ms        INTEGER NOT NULL,
        recorded_at   TEXT    NOT NULL,
        sync_status   TEXT    NOT NULL DEFAULT 'pending'
                      CHECK (sync_status IN ('pending', 'synced', 'rejected')),
        reject_reason TEXT
      )''');
    batch.execute('CREATE INDEX laps_status_idx ON laps (sync_status)');
    batch.execute('CREATE INDEX laps_track_idx ON laps (track_id)');
    // Última clasificación descargada de cada circuito.
    batch.execute('''
      CREATE TABLE leaderboard_cache (
        track_id    TEXT    NOT NULL,
        position    INTEGER NOT NULL,
        driver_id   TEXT    NOT NULL,
        best_lap_ms INTEGER NOT NULL,
        points      INTEGER NOT NULL,
        PRIMARY KEY (track_id, driver_id)
      )''');
    // server_time es el próximo updated_after; synced_at es la hora local de
    // la última sincronización correcta (solo para mostrarla).
    batch.execute('''
      CREATE TABLE sync_state (
        track_id    TEXT PRIMARY KEY,
        server_time TEXT NOT NULL,
        synced_at   TEXT NOT NULL
      )''');
    await batch.commit(noResult: true);
  }
}
