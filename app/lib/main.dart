import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/services/corpus_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = CorpusStore();
  await store.initialize();
  runApp(AndesApp(store: store));
}
