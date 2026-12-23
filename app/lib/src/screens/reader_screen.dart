import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../data/corpus_database.dart';
import '../models/corpus_models.dart';
import '../services/corpus_store.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.store,
    required this.pageId,
    this.initialPage,
  });

  final CorpusStore store;
  final int pageId;
  final PageRecord? initialPage;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  late final Future<PageRecord> _future;

  @override
  void initState() {
    super.initState();
    final dbPath = widget.store.databasePath;
    final initial = widget.initialPage;
    if (initial != null) {
      _future = Future.value(initial);
    } else if (dbPath == null) {
      _future = Future.error(StateError('Nenhum corpus instalado.'));
    } else {
      _future = CorpusDatabase(dbPath).loadPage(widget.pageId);
    }
  }

  Future<void> _copy(PageRecord page) async {
    await Clipboard.setData(
      ClipboardData(text: '${page.citation}\n\n${page.text}'),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Página copiada.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Leitura'),
        actions: [
          FutureBuilder<PageRecord>(
            future: _future,
            builder: (context, snapshot) {
              final page = snapshot.data;
              if (page == null) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Copiar página',
                onPressed: () => _copy(page),
                icon: const Icon(Icons.copy_rounded),
              );
            },
          ),
        ],
      ),
      body: FutureBuilder<PageRecord>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Não foi possível abrir a página: ${snapshot.error}'),
              ),
            );
          }
          final page = snapshot.data!;
          final theme = Theme.of(context);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          page.citation,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Fonte: ${page.sourceRelpath}',
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          'Markdown: ${page.mdRelpath}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SelectionArea(
                  child: Text(
                    page.text,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.55),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
