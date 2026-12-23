import 'package:material_ui/material_ui.dart';

import '../services/corpus_store.dart';
import 'corpus_screen.dart';
import 'search_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.store});

  final CorpusStore store;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          SearchScreen(
            store: widget.store,
            onOpenCorpus: () => setState(() => _selectedIndex = 1),
          ),
          CorpusScreen(store: widget.store),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.search_rounded),
            selectedIcon: Icon(Icons.search_rounded),
            label: 'Pesquisar',
          ),
          NavigationDestination(
            icon: Icon(Icons.storage_rounded),
            selectedIcon: Icon(Icons.storage_rounded),
            label: 'Corpus',
          ),
        ],
      ),
    );
  }
}
