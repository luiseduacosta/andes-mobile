import 'package:material_ui/material_ui.dart';

import '../data/corpus_database.dart';
import '../models/corpus_models.dart';
import '../services/corpus_store.dart';
import 'reader_screen.dart';

class ResultsScreen extends StatefulWidget {
  const ResultsScreen({
    super.key,
    required this.store,
    required this.queryText,
    required this.filters,
    this.initialSort = SearchSort.chronological,
  });

  final CorpusStore store;
  final String queryText;
  final SearchFilters filters;
  final SearchSort initialSort;

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  late SearchSort _sort;
  int _limit = 50;
  bool _exporting = false;
  Future<SearchResponse>? _future;

  @override
  void initState() {
    super.initState();
    _sort = widget.initialSort;
    _runSearch();
  }

  void _runSearch() {
    final dbPath = widget.store.databasePath;
    if (dbPath == null) {
      setState(() {
        _future = Future.error(StateError('Nenhum corpus instalado.'));
      });
      return;
    }
    setState(() {
      _future = CorpusDatabase(dbPath).search(
        SearchQuery(
          text: widget.queryText,
          filters: widget.filters,
          sort: _sort,
          limit: _limit,
        ),
      );
    });
  }

  void _loadMore() {
    _limit += 50;
    _runSearch();
  }

  Future<void> _exportDossier(SearchResponse response) async {
    if (_exporting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Exportar dossiê'),
        content: Text(
          'Serão exportadas todas as ${_formatNumber(response.total)} páginas '
          'correspondentes, em ordem cronológica. Em temas muito amplos o '
          'arquivo pode ficar grande.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Exportar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _exporting = true);
    try {
      final result = await widget.store.exportDossier(
        query: widget.queryText,
        filters: widget.filters,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Dossiê com ${_formatNumber(result.exportedPages)} páginas salvo em '
            '${result.outPath}',
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Falha ao exportar dossiê: $err')),
      );
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Resultados'),
        actions: [
          PopupMenuButton<SearchSort>(
            tooltip: 'Ordenação',
            icon: const Icon(Icons.sort_rounded),
            initialValue: _sort,
            onSelected: (value) {
              if (value == _sort) return;
              _sort = value;
              _runSearch();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: SearchSort.chronological,
                child: Text('Ordem cronológica'),
              ),
              PopupMenuItem(
                value: SearchSort.relevance,
                child: Text('Relevância (BM25)'),
              ),
            ],
          ),
        ],
      ),
      body: FutureBuilder<SearchResponse>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _ErrorView(error: snapshot.error.toString());
          }
          final data = snapshot.data!;
          final hits = data.hits;
          final hasMore = hits.length < data.total;
          return Column(
            children: [
              _ResultHeader(
                queryText: widget.queryText,
                filters: widget.filters,
                total: data.total,
                shown: hits.length,
                exporting: _exporting,
                onExport: () => _exportDossier(data),
              ),
              Expanded(
                child: hits.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Nenhuma página encontrada para esta combinação '
                            'de termos e filtros.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        itemCount: hits.length,
                        separatorBuilder: (context, index) => const SizedBox(height: 10),
                        itemBuilder: (context, index) => _ResultCard(
                          page: hits[index],
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => ReaderScreen(
                                  store: widget.store,
                                  pageId: hits[index].id,
                                  initialPage: hits[index],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
              if (hasMore)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _loadMore,
                      icon: const Icon(Icons.expand_more_rounded),
                      label: Text(
                        'Carregar mais (${_formatNumber(hits.length)} de '
                        '${_formatNumber(data.total)})',
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ResultHeader extends StatelessWidget {
  const _ResultHeader({
    required this.queryText,
    required this.filters,
    required this.total,
    required this.shown,
    required this.exporting,
    required this.onExport,
  });

  final String queryText;
  final SearchFilters filters;
  final int total;
  final int shown;
  final bool exporting;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '“$queryText”',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                '${_formatNumber(total)} páginas em ${_formatNumber(shown)} exibidas '
                '• ${filters.summary}',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: exporting ? null : onExport,
                  icon: exporting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.file_download_outlined),
                  label: Text(
                    exporting ? 'Exportando…' : 'Exportar dossiê Markdown',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.page, required this.onTap});

  final PageRecord page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snippet = (page.snippet ?? page.text).replaceAll(RegExp(r'\s+'), ' ').trim();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                page.citation,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                snippet,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 44,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Não foi possível executar a busca.',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  'Verifique o equilíbrio de aspas e parênteses e use os '
                  'operadores AND, OR e NOT em maiúsculas.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                Text(
                  error,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _formatNumber(int value) {
  return value.toString().replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'),
        (_) => '.',
      );
}
