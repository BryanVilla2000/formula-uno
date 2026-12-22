/// URL del backend, fijada al compilar:
///
///     flutter run --dart-define=API_URL=http://192.168.1.50:8080
///
/// - Emulador de Android (valor por defecto): http://10.0.2.2:8080
/// - Simulador de iOS: http://localhost:8080
/// - Teléfono físico: `http://IP_DEL_ORDENADOR:8080` (misma red wifi)
const apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:8080',
);
