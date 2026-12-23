import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/corpus_models.dart';
import '../services/corpus_store.dart';

class CorpusScreen extends StatelessWidget {
  const CorpusScreen({super.key, required this.store});

  final CorpusStore store;

  String _number(int value) {
    final digits = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  void _showMessage(BuildContext context, String text, {bool error = false}) {
    if (!context.mounted) return;
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? scheme.error : null,
      ),
    );
  }

  Future<void> _importPackage(BuildContext context) async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Selecionar pacote do corpus (.zip)',
        type: FileType.custom,
        allowedExtensions: const ['zip'],
      );
      if (picked == null) return;
      String zipPath;
      if (picked.path != null) {
        zipPath = picked.path!;
      } else {
        final tmp = await getTemporaryDirectory();
        final file = File(p.join(tmp.path, picked.name));
        await file.writeAsBytes(await picked.readAsBytes(), flush: true);
        zipPath = file.path;
      }
      await store.importPackageFile(zipPath);
      if (context.mounted) {
        _showMessage(context, 'Corpus atualizado com sucesso.');
      }
    } catch (err) {
      if (context.mounted) {
        _showMessage(context, 'Falha ao importar o pacote: $err', error: true);
      }
    }
  }

  Future<void> _downloadPackage(BuildContext context) async {
    final controller = TextEditingController(
      text: CorpusStore.configuredManifestUrl,
    );
    final url = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Baixar corpus da internet'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'URL do manifesto *_latest.json',
            hintText: 'https://exemplo.org/andes_corpus_latest.json',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Baixar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url == null || url.isEmpty) return;

    try {
      final uri = Uri.parse(url);
      if (!uri.hasScheme || uri.scheme != 'https') {
        throw const FormatException('Use uma URL HTTPS válida.');
      }
      await store.downloadAndInstallManifest(uri);
      if (context.mounted) {
        _showMessage(context, 'Pacote baixado e instalado.');
      }
    } catch (err) {
      if (context.mounted) {
        _showMessage(context, 'Falha no download: $err', error: true);
      }
    }
  }

  Future<void> _reinstallDemo(BuildContext context) async {
    try {
      await store.reinstallDemo();
      if (context.mounted) {
        _showMessage(context, 'Corpus de demonstração reinstalado.');
      }
    } catch (err) {
      if (context.mounted) {
        _showMessage(context, 'Falha ao reinstalar: $err', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final theme = Theme.of(context);
        final meta = store.metadata;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Corpus'),
            actions: [
              IconButton(
                tooltip: 'Recarregar',
                onPressed: store.busy ? null : () => store.initialize(),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (store.busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
              ],
              if (store.error != null) ...[
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      store.error!,
                      style: TextStyle(color: theme.colorScheme.onErrorContainer),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (meta != null)
                _MetadataCard(meta: meta, formatNumber: _number)
              else
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Nenhum corpus instalado.'),
                  ),
                ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Atualizar o acervo',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Importe um pacote .zip gerado pela ferramenta Python '
                        'ou baixe um pacote publicado com manifesto HTTPS.',
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: store.busy
                            ? null
                            : () => _importPackage(context),
                        icon: const Icon(Icons.file_open_rounded),
                        label: const Text('Importar pacote .zip'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: store.busy
                            ? null
                            : () => _downloadPackage(context),
                        icon: const Icon(Icons.cloud_download_rounded),
                        label: const Text('Baixar da internet'),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: store.busy
                            ? null
                            : () => _reinstallDemo(context),
                        icon: const Icon(Icons.restart_alt_rounded),
                        label: const Text('Reinstalar corpus de demonstração'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Formato do pacote',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'O arquivo .zip contém corpus_index.sqlite e manifest.json. '
                        'Antes de substituir o corpus ativo, o app verifica o '
                        'SHA-256 do SQLite, a versão do schema e as contagens.',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Schema suportado: 1 • Funciona offline após a instalação.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MetadataCard extends StatelessWidget {
  const _MetadataCard({required this.meta, required this.formatNumber});

  final CorpusMetadata meta;
  final String Function(int) formatNumber;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDemo = meta.corpusVersion.startsWith('demo.');
    final built = meta.builtAt.isEmpty
        ? 'data desconhecida'
        : meta.builtAt.replaceFirst('T', ' ').replaceFirst('Z', ' UTC');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Corpus ativo',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (isDemo)
                  Chip(
                    label: const Text('Demonstração'),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _InfoRow(label: 'Versão', value: meta.corpusVersion),
            _InfoRow(label: 'Construído em', value: built),
            _InfoRow(
              label: 'Documentos',
              value: formatNumber(meta.documentCount),
            ),
            _InfoRow(
              label: 'Páginas indexadas',
              value: formatNumber(meta.indexedPageCount),
            ),
            _InfoRow(
              label: 'Páginas no catálogo',
              value: formatNumber(meta.catalogPageCount),
            ),
            _InfoRow(
              label: 'Páginas em branco',
              value: formatNumber(meta.blankPageCount),
            ),
            _InfoRow(
              label: 'Documentos sem paginação',
              value: formatNumber(meta.unpaginatedDocumentCount),
            ),
            const SizedBox(height: 8),
            Text(
              'Busca local com SQLite FTS5; nenhum dado sai do aparelho.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          const SizedBox(width: 12),
          Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
