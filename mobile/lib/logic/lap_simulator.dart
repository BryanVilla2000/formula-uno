import 'dart:math';

/// Reglas de la vuelta simulada, separadas del temporizador para poder probarlas.
class LapSimulator {
  LapSimulator({Random? random}) : _random = random ?? Random();

  static const minLapMs = 60000;
  static const maxLapMs = 95000;

  /// La vuelta dura unos 8 s reales; el cronómetro corre acelerado para llegar
  /// al tiempo final justo al terminar.
  static const realDuration = Duration(seconds: 8);

  final Random _random;

  int nextLapMs() => minLapMs + _random.nextInt(maxLapMs - minLapMs + 1);

  /// Tiempo de vuelta que debe mostrar el cronómetro tras [real] tiempo real.
  static int displayedMs(Duration real, int targetLapMs) {
    final fraction = real.inMicroseconds / realDuration.inMicroseconds;
    return (targetLapMs * fraction.clamp(0.0, 1.0)).round();
  }
}
