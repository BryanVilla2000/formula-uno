import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

/// Avisa a Flutter si el visor no puede mostrar el modelo. Se escucha en fase de
/// captura porque estos eventos no suben hasta `window`, y se filtra el origen
/// para que otros errores de la página no oculten un coche que sí se ve.
const viewerErrorJs = '''
window.addEventListener('error', function (e) {
  var tag = e.target && e.target.tagName;
  if (tag === 'MODEL-VIEWER' || tag === 'SCRIPT') {
    CarStatus.postMessage('error');
  }
}, true);
''';

/// Visor 3D del monoplaza. El modelo va dentro de la app (funciona en modo
/// avión); si falta o no carga se muestra una imagen fija y la app sigue.
class CarViewer extends StatefulWidget {
  const CarViewer({super.key, required this.modelAvailable});

  final bool modelAvailable;

  @override
  State<CarViewer> createState() => _CarViewerState();
}

class _CarViewerState extends State<CarViewer> {
  bool _failed = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.modelAvailable || _failed) return const _Fallback();
    return ModelViewer(
      // En web el visor pide el archivo por URL, y Flutter publica los recursos
      // dentro de otra carpeta `assets/`.
      src: kIsWeb ? 'assets/assets/models/car.glb' : 'assets/models/car.glb',
      alt: 'Monoplaza de Fórmula 1 en 3D',
      autoRotate: true,
      cameraControls: true,
      disableZoom: false,
      backgroundColor: const Color(0xFFF1F2F5),
      relatedJs: viewerErrorJs,
      javascriptChannels: {
        JavascriptChannel('CarStatus', onMessageReceived: (_) {
          if (mounted) setState(() => _failed = true);
        }),
      },
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/car_fallback.png',
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const Center(
        child: Icon(Icons.directions_car, size: 96),
      ),
    );
  }
}
