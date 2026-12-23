import 'package:andes_mobile/src/models/corpus_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('builds the expected citation format', () {
    const page = PageRecord(
      id: 1,
      year: 2019,
      meetingType: 'conad',
      meetingNum: 64,
      docType: 'relatorio_final',
      pageNum: 343,
      isPaginated: true,
      mdRelpath: 'conads/example.md',
      sourceRelpath: 'Conads/example.pdf',
      text: 'texto',
    );
    expect(
      page.citation,
      '2019 | 64º CONAD (Relatório Final) | p. 343',
    );
  });

  test('uses section citations for unpaginated documents', () {
    const page = PageRecord(
      id: 2,
      year: 1987,
      meetingType: 'conad_extraordinario',
      meetingNum: 1,
      docType: 'caderno_anexo',
      pageNum: 2,
      isPaginated: false,
      mdRelpath: 'x.md',
      sourceRelpath: 'x.odt',
      text: 'texto',
    );
    expect(
      page.citation,
      '1987 | 1º CONAD Extraordinário (Caderno Anexo) | sec. 2',
    );
  });

  test('parses corpus metadata and filters', () {
    final metadata = CorpusMetadata.fromValues({
      'schema_version': '1',
      'corpus_version': 'demo.1',
      'built_at': '2025-01-01T00:00:00Z',
      'document_count': '3',
      'indexed_page_count': '6',
      'catalog_page_count': '6',
      'blank_page_count': '0',
      'unpaginated_document_count': '0',
    });
    expect(metadata.documentCount, 3);
    expect(metadata.indexedPageCount, 6);

    const filters = SearchFilters(
      meetingType: 'conad',
      docType: 'relatorio_final',
      fromYear: 2000,
      toYear: 2010,
    );
    expect(filters.summary, contains('CONAD'));
    expect(filters.summary, contains('2000–2010'));
  });
}
