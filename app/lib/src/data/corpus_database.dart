import 'dart:io';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import '../models/corpus_models.dart';

class _WhereParts {
  const _WhereParts(this.sql, this.params);

  final String sql;
  final List<Object?> params;
}

_WhereParts _buildWhere(String query, SearchFilters filters) {
  final clauses = <String>['pages_fts MATCH ?'];
  final params = <Object?>[query];

  if (filters.meetingType != null) {
    clauses.add('p.meeting_type = ?');
    params.add(filters.meetingType);
  }
  if (filters.docType != null) {
    clauses.add('p.doc_type = ?');
    params.add(filters.docType);
  }
  if (filters.fromYear != null) {
    clauses.add('p.year >= ?');
    params.add(filters.fromYear);
  }
  if (filters.toYear != null) {
    clauses.add('p.year <= ?');
    params.add(filters.toYear);
  }
  return _WhereParts(clauses.join(' AND '), params);
}

CorpusMetadata _loadMetadataSync(String dbPath) {
  final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
  try {
    final rows = db.select('SELECT key, value FROM corpus_meta');
    final values = <String, String>{
      for (final row in rows)
        row['key'].toString(): row['value'].toString(),
    };
    return CorpusMetadata.fromValues(values);
  } finally {
    db.close();
  }
}

SearchResponse _searchSync(
  String dbPath,
  String queryText,
  SearchFilters filters,
  SearchSort sort,
  int limit,
) {
  final where = _buildWhere(queryText, filters);
  final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
  try {
    final countRow = db.select(
      'SELECT COUNT(*) AS total FROM pages_fts '
      'JOIN pages p ON p.id = pages_fts.rowid WHERE ${where.sql}',
      where.params,
    ).first;
    final total = parseIndexInt(countRow['total']);
    final order = sort == SearchSort.relevance
        ? 'bm25(pages_fts)'
        : 'p.year, p.meeting_type, p.meeting_num, p.doc_type, p.page_num, p.md_relpath';
    final rows = db.select(
      "SELECT p.*, snippet(pages_fts, 0, '[', ']', ' ... ', 28) AS snippet "
      'FROM pages_fts JOIN pages p ON p.id = pages_fts.rowid '
      'WHERE ${where.sql} ORDER BY $order LIMIT ?',
      [...where.params, limit],
    );
    return SearchResponse(
      total: total,
      hits: rows.map((row) => PageRecord.fromMap(row)).toList(growable: false),
    );
  } finally {
    db.close();
  }
}

StatsSummary _statsSync(
  String dbPath,
  String queryText,
  SearchFilters filters,
) {
  final where = _buildWhere(queryText, filters);
  final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
  try {
    final rows = db.select(
      'SELECT p.year, p.meeting_type, p.meeting_num, p.doc_type, '
      'COUNT(*) AS hit_pages '
      'FROM pages_fts JOIN pages p ON p.id = pages_fts.rowid '
      'WHERE ${where.sql} '
      'GROUP BY p.year, p.meeting_type, p.meeting_num, p.doc_type '
      'ORDER BY p.year, p.meeting_type, p.meeting_num, p.doc_type',
      where.params,
    );
    final statsRows = rows
        .map(
          (row) => StatsRow(
            year: parseIndexInt(row['year']),
            meetingType: row['meeting_type'].toString(),
            meetingNum: parseIndexInt(row['meeting_num']),
            docType: row['doc_type'].toString(),
            hitPages: parseIndexInt(row['hit_pages']),
          ),
        )
        .toList(growable: false);
    final byDecade = <int, int>{};
    for (final row in statsRows) {
      final decade = (row.year ~/ 10) * 10;
      byDecade[decade] = (byDecade[decade] ?? 0) + row.hitPages;
    }
    final sorted = [...statsRows]..sort((a, b) {
        final byCount = b.hitPages.compareTo(a.hitPages);
        return byCount != 0 ? byCount : a.year.compareTo(b.year);
      });
    return StatsSummary(
      totalPages: statsRows.fold(0, (sum, row) => sum + row.hitPages),
      documentCount: statsRows.length,
      byDecade: byDecade,
      top: sorted.take(20).toList(growable: false),
    );
  } finally {
    db.close();
  }
}

PageRecord _loadPageSync(String dbPath, int pageId) {
  final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
  try {
    final rows = db.select('SELECT * FROM pages WHERE id = ?', [pageId]);
    if (rows.isEmpty) {
      throw StateError('Página não encontrada: $pageId');
    }
    return PageRecord.fromMap(rows.first);
  } finally {
    db.close();
  }
}

Future<DossierExport> _exportDossierAsync(
  String dbPath,
  String queryText,
  SearchFilters filters,
  String outPath,
  int limit,
) async {
  final where = _buildWhere(queryText, filters);
  final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
  try {
    final countRow = db.select(
      'SELECT COUNT(*) AS total FROM pages_fts '
      'JOIN pages p ON p.id = pages_fts.rowid WHERE ${where.sql}',
      where.params,
    ).first;
    final total = parseIndexInt(countRow['total']);

    var sql =
        'SELECT p.* FROM pages_fts JOIN pages p ON p.id = pages_fts.rowid '
        'WHERE ${where.sql} '
        'ORDER BY p.year, p.meeting_type, p.meeting_num, p.doc_type, '
        'p.page_num, p.md_relpath';
    final params = <Object?>[...where.params];
    if (limit > 0) {
      sql += ' LIMIT ?';
      params.add(limit);
    }
    final rows = db.select(sql, params);

    final outFile = File(outPath);
    await outFile.parent.create(recursive: true);
    final sink = outFile.openWrite();
    final safeQuery = queryText.replaceAll('`', r'\`');
    final exported = rows.length;
    try {
      sink.writeln('# Research Dossier: `$safeQuery`');
      sink.writeln();
      sink.writeln(
        '- **Matching pages:** ${_formatCount(total)}'
        '${exported < total ? ' (exported: ${_formatCount(exported)})' : ''}',
      );
      sink.writeln('- **Filters:** ${filters.summary}');
      sink.writeln();
      sink.writeln('---');
      sink.writeln();

      (int, String, int, String)? currentDoc;
      for (final row in rows) {
        final record = PageRecord.fromMap(row);
        final docKey = (
          record.year,
          record.meetingType,
          record.meetingNum,
          record.docType,
        );
        if (docKey != currentDoc) {
          currentDoc = docKey;
          sink.writeln(
            '## ${record.year} — ${record.meetingNum}º '
            '${record.meetingLabel} (${record.docLabel})',
          );
          sink.writeln(
            '*Source:* `${record.sourceRelpath}` | '
            '*Markdown:* `${record.mdRelpath}`',
          );
          sink.writeln();
        }
        final unit = record.isPaginated ? 'Page' : 'Section';
        sink.writeln('### $unit ${record.pageNum}');
        sink.writeln();
        sink.writeln(record.text.trim());
        sink.writeln();
        sink.writeln('---');
        sink.writeln();
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    return DossierExport(
      totalMatches: total,
      exportedPages: exported,
      outPath: outPath,
    );
  } finally {
    db.close();
  }
}

String _formatCount(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

class CorpusDatabase {
  const CorpusDatabase(this.dbPath);

  final String dbPath;

  Future<CorpusMetadata> loadMetadata() {
    return Isolate.run(() => _loadMetadataSync(dbPath));
  }

  Future<SearchResponse> search(SearchQuery query) {
    return Isolate.run(
      () => _searchSync(
        dbPath,
        query.text,
        query.filters,
        query.sort,
        query.limit,
      ),
    );
  }

  Future<StatsSummary> stats(String query, SearchFilters filters) {
    return Isolate.run(() => _statsSync(dbPath, query, filters));
  }

  Future<PageRecord> loadPage(int pageId) {
    return Isolate.run(() => _loadPageSync(dbPath, pageId));
  }

  Future<DossierExport> exportDossier({
    required String query,
    required SearchFilters filters,
    required String outPath,
    int limit = 0,
  }) {
    return Isolate.run(
      () => _exportDossierAsync(
        dbPath,
        query,
        filters,
        outPath,
        limit,
      ),
    );
  }
}
