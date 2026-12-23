import 'dart:io';

import 'package:andes_mobile/src/data/corpus_database.dart';
import 'package:andes_mobile/src/models/corpus_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CorpusDatabase database;
  late String dbPath;

  setUpAll(() {
    dbPath = File('assets/demo/corpus_index.sqlite').absolute.path;
    database = CorpusDatabase(dbPath);
  });

  test('opens demo SQLite/FTS5 corpus and runs core operations', () async {
    final metadata = await database.loadMetadata();
    expect(metadata.schemaVersion, 1);
    expect(metadata.corpusVersion, 'demo.1');
    expect(metadata.documentCount, 3);
    expect(metadata.indexedPageCount, 6);

    final result = await database.search(
      const SearchQuery(
        text: 'sindicato AND universidade',
        limit: 10,
      ),
    );
    expect(result.total, 1);
    expect(result.hits.single.citation, contains('1º CONAD'));

    final page = await database.loadPage(result.hits.single.id);
    expect(page.text, contains('ANDES-SN'));

    final summary = await database.stats('sindicato', const SearchFilters());
    expect(summary.totalPages, 1);
    expect(summary.documentCount, 1);

    final tempDir = await Directory.systemTemp.createTemp('andes_dossier_test_');
    try {
      final outPath = '${tempDir.path}/dossier.md';
      final exported = await database.exportDossier(
        query: 'sindicato',
        filters: const SearchFilters(),
        outPath: outPath,
      );
      expect(exported.totalMatches, 1);
      expect(exported.exportedPages, 1);
      final content = await File(outPath).readAsString();
      expect(content, contains('# Research Dossier'));
      expect(content, contains('### Page 1'));
    } finally {
      await tempDir.delete(recursive: true);
    }
  });
}
