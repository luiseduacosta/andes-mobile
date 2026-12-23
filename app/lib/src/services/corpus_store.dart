import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/corpus_database.dart';
import '../models/corpus_models.dart';

const String _demoAssetPath = 'assets/demo/corpus_index.sqlite';
const int _supportedSchemaVersion = 1;
const String _packageFormat = 'andes-corpus-zip-v1';

class CorpusStore extends ChangeNotifier {
  static const String configuredManifestUrl = String.fromEnvironment(
    'CORPUS_MANIFEST_URL',
    defaultValue: '',
  );

  Directory? _rootDir;
  String? _databasePath;
  CorpusMetadata? _metadata;
  String? _error;
  bool _busy = false;

  String? get databasePath => _databasePath;
  CorpusMetadata? get metadata => _metadata;
  String? get error => _error;
  bool get busy => _busy;
  bool get hasCorpus => _databasePath != null && _metadata != null;

  Future<void> initialize() async {
    _setBusy(true);
    _error = null;
    notifyListeners();
    try {
      final support = await getApplicationSupportDirectory();
      _rootDir = Directory(p.join(support.path, 'andes_corpus'));
      await _rootDir!.create(recursive: true);

      final activeDb = File(
        p.join(_rootDir!.path, 'active', 'corpus_index.sqlite'),
      );
      if (await activeDb.exists()) {
        try {
          await _activateDatabase(activeDb);
          return;
        } catch (_) {
          // A damaged installation falls back to the bundled demo corpus.
        }
      }
      await _installDemoInternal();
      await _activateDatabase(
        File(p.join(_rootDir!.path, 'active', 'corpus_index.sqlite')),
      );
    } catch (err) {
      _error = 'Não foi possível preparar o corpus: $err';
      _databasePath = null;
      _metadata = null;
    } finally {
      _setBusy(false);
    }
  }

  Future<void> reinstallDemo() {
    return _runBusy(() async {
      await _installDemoInternal();
      await _activateDatabase(
        File(p.join(_rootDir!.path, 'active', 'corpus_index.sqlite')),
      );
    });
  }

  Future<void> importPackageFile(String zipPath) {
    return _runBusy(() async {
      await _installPackageFile(File(zipPath));
      await _activateDatabase(
        File(p.join(_rootDir!.path, 'active', 'corpus_index.sqlite')),
      );
    });
  }

  Future<void> downloadAndInstallManifest(Uri manifestUri) {
    return _runBusy(() async {
      final root = _rootDir!;
      final downloads = Directory(p.join(root.path, 'downloads'));
      await downloads.create(recursive: true);

      final manifestResponse = await http.get(manifestUri);
      if (manifestResponse.statusCode != 200) {
        throw StateError(
          'Falha ao baixar o manifesto (${manifestResponse.statusCode}).',
        );
      }
      final release = jsonDecode(utf8.decode(manifestResponse.bodyBytes));
      if (release is! Map<String, dynamic>) {
        throw const FormatException('Manifesto de versão inválido.');
      }
      final packageFile = release['package_file']?.toString();
      final expectedSha = release['package_sha256']?.toString().toLowerCase();
      if (packageFile == null || packageFile.isEmpty || expectedSha == null) {
        throw const FormatException('Manifesto sem pacote ou checksum.');
      }

      final packageUri = manifestUri.resolve(packageFile);
      final tempZip = File(
        p.join(
          downloads.path,
          'download_${DateTime.now().millisecondsSinceEpoch}.zip',
        ),
      );
      final client = http.Client();
      IOSink? sink;
      try {
        final request = http.Request('GET', packageUri);
        final response = await client.send(request);
        if (response.statusCode != 200) {
          throw StateError('Falha ao baixar o pacote (${response.statusCode}).');
        }
        sink = tempZip.openWrite();
        await sink.addStream(response.stream);
        await sink.flush();
        await sink.close();
        sink = null;

        final actualSha = await _sha256OfFile(tempZip);
        if (actualSha.toLowerCase() != expectedSha) {
          throw const FormatException('Checksum do pacote baixado inválido.');
        }
        await _installPackageFile(tempZip);
        await _activateDatabase(
          File(p.join(root.path, 'active', 'corpus_index.sqlite')),
        );
      } finally {
        if (sink != null) {
          await sink.close();
        }
        client.close();
        if (await tempZip.exists()) {
          await tempZip.delete();
        }
      }
    });
  }

  Future<DossierExport> exportDossier({
    required String query,
    required SearchFilters filters,
    int limit = 0,
  }) async {
    final dbPath = _databasePath;
    if (dbPath == null) {
      throw StateError('Nenhum corpus instalado.');
    }
    final documents = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(documents.path, 'andes_dossiers'));
    await dir.create(recursive: true);

    final slug = _slugify(query);
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('-', '')
        .split('.')
        .first;
    final outPath = p.join(dir.path, 'dossie_${slug}_$stamp.md');
    return CorpusDatabase(dbPath).exportDossier(
      query: query,
      filters: filters,
      outPath: outPath,
      limit: limit,
    );
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    _setBusy(true);
    _error = null;
    notifyListeners();
    try {
      await action();
    } catch (err) {
      _error = err.toString();
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  Future<void> _activateDatabase(File dbFile) async {
    if (!await dbFile.exists()) {
      throw StateError('Banco do corpus não encontrado.');
    }
    final metadata = await CorpusDatabase(dbFile.path).loadMetadata();
    if (metadata.schemaVersion != _supportedSchemaVersion) {
      throw FormatException(
        'Schema do corpus incompatível: ${metadata.schemaVersion}.',
      );
    }
    _databasePath = dbFile.path;
    _metadata = metadata;
  }

  Future<void> _installDemoInternal() async {
    final bytes = await rootBundle.load(_demoAssetPath);
    final activeDir = Directory(p.join(_rootDir!.path, 'active'));
    await activeDir.create(recursive: true);
    final target = File(p.join(activeDir.path, 'corpus_index.sqlite'));
    final temp = File('${target.path}.tmp');
    await temp.writeAsBytes(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      flush: true,
    );
    if (await target.exists()) {
      await target.delete();
    }
    await temp.rename(target.path);
  }

  Future<void> _installPackageFile(File zipFile) async {
    if (!await zipFile.exists()) {
      throw StateError('Arquivo de pacote não encontrado.');
    }
    final root = _rootDir!;
    final staging = Directory(
      p.join(root.path, 'staging_${DateTime.now().microsecondsSinceEpoch}'),
    );
    await staging.create(recursive: true);
    InputFileStream? input;
    try {
      input = InputFileStream(zipFile.path);
      final archive = ZipDecoder().decodeStream(input, verify: true);
      final manifestEntry = archive.find('manifest.json');
      final sqliteEntry = archive.find('corpus_index.sqlite');
      if (manifestEntry == null || sqliteEntry == null) {
        throw const FormatException(
          'Pacote inválido: manifest.json ou corpus_index.sqlite ausente.',
        );
      }
      if (!manifestEntry.isFile || !sqliteEntry.isFile) {
        throw const FormatException('Pacote contém entradas inválidas.');
      }

      final manifestBytes = manifestEntry.readBytes();
      if (manifestBytes == null) {
        throw const FormatException('Não foi possível ler o manifesto.');
      }
      final manifest = jsonDecode(utf8.decode(manifestBytes));
      if (manifest is! Map<String, dynamic>) {
        throw const FormatException('Manifesto inválido.');
      }
      if (manifest['schema_version'] != _supportedSchemaVersion ||
          manifest['package_format'] != _packageFormat) {
        throw const FormatException('Versão ou formato de pacote incompatível.');
      }
      final expectedSqliteSha =
          manifest['sqlite_sha256']?.toString().toLowerCase();
      if (expectedSqliteSha == null || expectedSqliteSha.isEmpty) {
        throw const FormatException('Manifesto sem sqlite_sha256.');
      }

      final stagedSqlite = File(p.join(staging.path, 'corpus_index.sqlite'));
      final output = OutputFileStream(stagedSqlite.path);
      try {
        sqliteEntry.writeContent(output);
      } finally {
        await output.close();
      }
      await input.close();
      input = null;

      final actualSqliteSha = await _sha256OfFile(stagedSqlite);
      if (actualSqliteSha.toLowerCase() != expectedSqliteSha) {
        throw const FormatException('Checksum do banco SQLite inválido.');
      }

      final stagedMeta = await CorpusDatabase(stagedSqlite.path).loadMetadata();
      if (stagedMeta.schemaVersion != _supportedSchemaVersion) {
        throw const FormatException('Schema SQLite incompatível.');
      }
      final manifestVersion = manifest['corpus_version']?.toString();
      if (manifestVersion == null ||
          stagedMeta.corpusVersion != manifestVersion) {
        throw const FormatException(
          'Versão do manifesto não corresponde ao banco SQLite.',
        );
      }
      final manifestPageCount = manifest['indexed_page_count'];
      if (manifestPageCount is int &&
          stagedMeta.indexedPageCount != manifestPageCount) {
        throw const FormatException(
          'Contagem de páginas do manifesto não corresponde ao banco SQLite.',
        );
      }

      final manifestFile = File(p.join(staging.path, 'manifest.json'));
      await manifestFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(manifest),
        flush: true,
      );

      final activeDir = Directory(p.join(root.path, 'active'));
      final backupDir = Directory(p.join(root.path, 'active_backup'));
      if (await backupDir.exists()) {
        await backupDir.delete(recursive: true);
      }
      if (await activeDir.exists()) {
        await activeDir.rename(backupDir.path);
      }
      try {
        await staging.rename(activeDir.path);
      } catch (_) {
        if (await backupDir.exists() && !await activeDir.exists()) {
          await backupDir.rename(activeDir.path);
        }
        rethrow;
      }
      if (await backupDir.exists()) {
        await backupDir.delete(recursive: true);
      }
    } finally {
      if (input != null) {
        await input.close();
      }
      if (await staging.exists()) {
        await staging.delete(recursive: true);
      }
    }
  }

  Future<String> _sha256OfFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  String _slugify(String value) {
    final normalized = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (normalized.isEmpty) return 'pesquisa';
    return normalized.length > 40 ? normalized.substring(0, 40) : normalized;
  }

  void _setBusy(bool value) {
    _busy = value;
    if (!value) {
      notifyListeners();
    }
  }
}
