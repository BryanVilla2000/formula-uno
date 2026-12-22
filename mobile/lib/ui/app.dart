import 'package:material_ui/material_ui.dart';

import '../logic/leaderboard_controller.dart';
import '../logic/simulation_controller.dart';
import 'leaderboard_page.dart';
import 'simulation_page.dart';

class FunoApp extends StatefulWidget {
  const FunoApp({
    super.key,
    required this.simulation,
    required this.leaderboard,
    required this.modelAvailable,
  });

  final SimulationController simulation;
  final LeaderboardController leaderboard;
  final bool modelAvailable;

  @override
  State<FunoApp> createState() => _FunoAppState();
}

class _FunoAppState extends State<FunoApp> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fórmula Uno',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFC8102E)),
        useMaterial3: true,
      ),
      home: Scaffold(
        appBar: AppBar(
          title: Text(_tab == 0 ? 'Simulación' : 'Clasificación'),
        ),
        // IndexedStack mantiene viva la simulación al cambiar de pestaña.
        body: IndexedStack(
          index: _tab,
          children: [
            SimulationPage(
              controller: widget.simulation,
              modelAvailable: widget.modelAvailable,
            ),
            LeaderboardPage(controller: widget.leaderboard),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) {
            setState(() => _tab = i);
            if (i == 1) widget.leaderboard.refresh();
          },
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.sports_motorsports), label: 'Simulación'),
            NavigationDestination(
                icon: Icon(Icons.leaderboard), label: 'Clasificación'),
          ],
        ),
      ),
    );
  }
}
