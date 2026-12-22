import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

/// Visor 3D del monoplaza. El modelo va dentro de la app (funciona en modo
/// avión); si no está disponible se muestra una imagen fija y la app sigue.
class CarViewer extends StatelessWidget {
  const CarViewer({super.key, required this.modelAvailable});

  final bool modelAvailable;

  @override
  Widget build(BuildContext context) {
    if (!modelAvailable) return const _Fallback();
    return const ModelViewer(
      src: 'assets/models/car.glb',
      alt: 'Monoplaza de Fórmula 1 en 3D',
      autoRotate: true,
      cameraControls: true,
      disableZoom: false,
      backgroundColor: Color(0xFFF1F2F5),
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
