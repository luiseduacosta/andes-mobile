import 'package:material_ui/material_ui.dart';

import '../models/corpus_models.dart';
import '../services/corpus_store.dart';
import 'results_screen.dart';
import 'stats_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.store,
    required this.onOpenCorpus,
  });

  final CorpusStore store;
  final VoidCallback onOpenCorpus;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _queryController = TextEditingController();
  final _fromYearController = TextEditingController();
  final _toYearController = TextEditingController();

  String _meetingType = 'all';
  String _docType = 'all';

  static const _examples = [
    'sindicato',
    'educacao AND universidade',
    '"autonomia universitaria"',
    'feminis*',
    'greve',
  ];

  @override
  void dispose() {
    _queryController.dispose();
    _fromYearController.dispose();
    _toYearController.dispose();
    super.dispose();
  }

  int? _parseYear(TextEditingController controller, String label) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    final value = int.tryParse(text);
    if (value == null || value < 1900 || value > 2200) {
      throw FormatException('Ano inválido em "$label".');
    }
    return value;
  }

  SearchFilters _buildFilters() {
    final fromYear = _parseYear(_fromYearController, 'ano inicial');
    final toYear = _parseYear(_toYearController, 'ano final');
    if (fromYear != null && toYear != null && fromYear > toYear) {
      throw const FormatException(
        'O ano inicial não pode ser maior que o ano final.',
      );
    }
    return SearchFilters(
      meetingType: _meetingType == 'all' ? null : _meetingType,
      docType: _docType == 'all' ? null : _docType,
      fromYear: fromYear,
      toYear: toYear,
    );
  }

  bool _validateQuery() {
    final query = _queryController.text.trim();
    if (query.isEmpty) {
      _showMessage('Digite uma expressão de busca.');
      return false;
    }
    if (!widget.store.hasCorpus) {
      _showMessage('Instale ou selecione um corpus primeiro.');
      widget.onOpenCorpus();
      return false;
    }
    return true;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _submitSearch() {
    if (!_validateQuery()) return;
    try {
      final filters = _buildFilters();
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ResultsScreen(
            store: widget.store,
            queryText: _queryController.text.trim(),
            filters: filters,
          ),
        ),
      );
    } on FormatException catch (err) {
      _showMessage(err.message);
    }
  }

  void _openStats() {
    if (!_validateQuery()) return;
    try {
      final filters = _buildFilters();
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StatsScreen(
            store: widget.store,
            queryText: _queryController.text.trim(),
            filters: filters,
          ),
        ),
      );
    } on FormatException catch (err) {
      _showMessage(err.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metadata = widget.store.metadata;

    return Scaffold(
      appBar: AppBar(
        leadingWidth: 60,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.asset(
              'assets/logo_unidade_classista.jpg',
              fit: BoxFit.contain,
              semanticLabel: 'Logo Unidade Classista',
            ),
          ),
        ),
        title: const Text('UNIDADE CLASSISTA - ANDES-SN - Congressos e CONADs - MOVIMENTO UNIVERSIDADE POPULAR'),
        actions: [
          IconButton(
            tooltip: 'Gerenciar corpus',
            onPressed: widget.onOpenCorpus,
            icon: const Icon(Icons.storage_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pesquisa nos Congressos e CONADs',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      metadata == null
                          ? 'Nenhum corpus carregado.'
                          : 'Corpus ativo: ${metadata.corpusVersion} • '
                                '${metadata.documentCount} documentos • '
                                '${metadata.indexedPageCount} páginas indexadas',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _queryController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submitSearch(),
              decoration: const InputDecoration(
                labelText: 'Expressão de busca',
                hintText: 'Ex.: sindicato AND universidade',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final example in _examples)
                  ActionChip(
                    label: Text(example),
                    onPressed: () {
                      _queryController.text = example;
                      _queryController.selection = TextSelection.collapsed(
                        offset: example.length,
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _meetingType,
              decoration: const InputDecoration(
                labelText: 'Tipo de encontro',
              ),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('Todos os encontros')),
                DropdownMenuItem(value: 'conad', child: Text('CONAD')),
                DropdownMenuItem(
                  value: 'conad_extraordinario',
                  child: Text('CONAD Extraordinário'),
                ),
                DropdownMenuItem(value: 'congresso', child: Text('Congresso')),
                DropdownMenuItem(
                  value: 'congresso_extraordinario',
                  child: Text('Congresso Extraordinário'),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _meetingType = value);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _docType,
              decoration: const InputDecoration(
                labelText: 'Tipo de documento',
              ),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('Todos os documentos')),
                DropdownMenuItem(
                  value: 'relatorio_final',
                  child: Text('Relatório Final'),
                ),
                DropdownMenuItem(
                  value: 'caderno_principal',
                  child: Text('Caderno Principal'),
                ),
                DropdownMenuItem(
                  value: 'caderno_anexo',
                  child: Text('Caderno Anexo'),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _docType = value);
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _fromYearController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Ano inicial',
                      hintText: '1981',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _toYearController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Ano final',
                      hintText: '2026',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _submitSearch,
              icon: const Icon(Icons.search_rounded),
              label: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Pesquisar'),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _openStats,
              icon: const Icon(Icons.insights_rounded),
              label: const Text('Ver distribuição e encontros'),
            ),
            const SizedBox(height: 20),
            Card(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.55,
              ),
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sintaxe da busca',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 8),
                    Text(
                      '• Maiúsculas/minúsculas e acentos são ignorados.\n'
                      '• Use * para prefixo: feminis*\n'
                      '• Use aspas para frase exata: "ensino superior"\n'
                      '• Use AND, OR e NOT em maiúsculas e parênteses para agrupar.',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
