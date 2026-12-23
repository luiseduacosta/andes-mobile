int parseIndexInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

String meetingTypeLabel(String value) {
  switch (value) {
    case 'conad':
      return 'CONAD';
    case 'conad_extraordinario':
      return 'CONAD Extraordinário';
    case 'congresso':
      return 'Congresso';
    case 'congresso_extraordinario':
      return 'Congresso Extraordinário';
    default:
      return value;
  }
}

String docTypeLabel(String value) {
  switch (value) {
    case 'relatorio_final':
      return 'Relatório Final';
    case 'caderno_principal':
      return 'Caderno Principal';
    case 'caderno_anexo':
      return 'Caderno Anexo';
    default:
      return value;
  }
}

class CorpusMetadata {
  const CorpusMetadata({
    required this.schemaVersion,
    required this.corpusVersion,
    required this.builtAt,
    required this.documentCount,
    required this.indexedPageCount,
    required this.catalogPageCount,
    required this.blankPageCount,
    required this.unpaginatedDocumentCount,
  });

  final int schemaVersion;
  final String corpusVersion;
  final String builtAt;
  final int documentCount;
  final int indexedPageCount;
  final int catalogPageCount;
  final int blankPageCount;
  final int unpaginatedDocumentCount;

  factory CorpusMetadata.fromValues(Map<String, String> values) {
    return CorpusMetadata(
      schemaVersion: parseIndexInt(values['schema_version']),
      corpusVersion: values['corpus_version'] ?? 'desconhecida',
      builtAt: values['built_at'] ?? '',
      documentCount: parseIndexInt(values['document_count']),
      indexedPageCount: parseIndexInt(values['indexed_page_count']),
      catalogPageCount: parseIndexInt(values['catalog_page_count']),
      blankPageCount: parseIndexInt(values['blank_page_count']),
      unpaginatedDocumentCount: parseIndexInt(values['unpaginated_document_count']),
    );
  }
}

class SearchFilters {
  const SearchFilters({
    this.meetingType,
    this.docType,
    this.fromYear,
    this.toYear,
  });

  final String? meetingType;
  final String? docType;
  final int? fromYear;
  final int? toYear;

  String get summary {
    final typeText = meetingType == null ? 'todos' : meetingTypeLabel(meetingType!);
    final docText = docType == null ? 'todos' : docTypeLabel(docType!);
    final yearText = (fromYear == null && toYear == null)
        ? 'todos os anos'
        : '${fromYear ?? 'início'}–${toYear ?? 'fim'}';
    return '$typeText • $docText • $yearText';
  }
}

enum SearchSort { chronological, relevance }

class SearchQuery {
  const SearchQuery({
    required this.text,
    this.filters = const SearchFilters(),
    this.sort = SearchSort.chronological,
    this.limit = 50,
  });

  final String text;
  final SearchFilters filters;
  final SearchSort sort;
  final int limit;
}

class PageRecord {
  const PageRecord({
    required this.id,
    required this.year,
    required this.meetingType,
    required this.meetingNum,
    required this.docType,
    required this.pageNum,
    required this.isPaginated,
    required this.mdRelpath,
    required this.sourceRelpath,
    required this.text,
    this.snippet,
  });

  final int id;
  final int year;
  final String meetingType;
  final int meetingNum;
  final String docType;
  final int pageNum;
  final bool isPaginated;
  final String mdRelpath;
  final String sourceRelpath;
  final String text;
  final String? snippet;

  String get meetingLabel => meetingTypeLabel(meetingType);
  String get docLabel => docTypeLabel(docType);
  String get unitPrefix => isPaginated ? 'p.' : 'sec.';

  String get citation =>
      '$year | $meetingNumº $meetingLabel ($docLabel) | $unitPrefix $pageNum';

  factory PageRecord.fromMap(Map<String, dynamic> map) {
    return PageRecord(
      id: parseIndexInt(map['id']),
      year: parseIndexInt(map['year']),
      meetingType: map['meeting_type']?.toString() ?? '',
      meetingNum: parseIndexInt(map['meeting_num']),
      docType: map['doc_type']?.toString() ?? '',
      pageNum: parseIndexInt(map['page_num']),
      isPaginated: parseIndexInt(map['is_paginated']) == 1,
      mdRelpath: map['md_relpath']?.toString() ?? '',
      sourceRelpath: map['source_relpath']?.toString() ?? '',
      text: map['text']?.toString() ?? '',
      snippet: map['snippet']?.toString(),
    );
  }
}

class SearchResponse {
  const SearchResponse({required this.total, required this.hits});

  final int total;
  final List<PageRecord> hits;
}

class StatsRow {
  const StatsRow({
    required this.year,
    required this.meetingType,
    required this.meetingNum,
    required this.docType,
    required this.hitPages,
  });

  final int year;
  final String meetingType;
  final int meetingNum;
  final String docType;
  final int hitPages;

  String get label =>
      '$year — $meetingNumº ${meetingTypeLabel(meetingType)} (${docTypeLabel(docType)})';
}

class StatsSummary {
  const StatsSummary({
    required this.totalPages,
    required this.documentCount,
    required this.byDecade,
    required this.top,
  });

  final int totalPages;
  final int documentCount;
  final Map<int, int> byDecade;
  final List<StatsRow> top;
}

class DossierExport {
  const DossierExport({
    required this.totalMatches,
    required this.exportedPages,
    required this.outPath,
  });

  final int totalMatches;
  final int exportedPages;
  final String outPath;
}
