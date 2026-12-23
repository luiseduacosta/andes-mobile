# Mobile Corpus Package Format

## Zip layout

Every release package contains exactly these two required entries:

```text
andes_corpus_<version>.zip
├── corpus_index.sqlite
└── manifest.json
```

## Manifest (`manifest.json`)

```json
{
  "schema_version": 1,
  "package_format": "andes-corpus-zip-v1",
  "corpus_version": "2026.c57c8b61ad08",
  "built_at": "2026-12-23T02:36:51Z",
  "document_count": 143,
  "indexed_page_count": 33310,
  "catalog_page_count": 33351,
  "blank_page_count": 41,
  "unpaginated_document_count": 0,
  "source_markdown_bytes": 98200000,
  "sqlite_file": "corpus_index.sqlite",
  "sqlite_bytes": 164300000,
  "sqlite_sha256": "<sha256 of corpus_index.sqlite>"
}
```

Exact sizes and timestamps are regenerated for every build.

## Release manifest (`*_latest.json`)

The small JSON file published beside the zip tells the app what to download:

```json
{
  "schema_version": 1,
  "corpus_version": "2026.c57c8b61ad08",
  "built_at": "2026-12-23T02:36:51Z",
  "package_file": "andes_corpus_2026.c57c8b61ad08.zip",
  "package_bytes": 61134836,
  "package_sha256": "<sha256 of the zip>",
  "document_count": 143,
  "indexed_page_count": 33310
}
```

Publish both the zip and `andes_corpus_latest.json` at the same HTTPS location. `package_file` is resolved relative to the manifest URL.

## SQLite schema

### `pages`

Same page/section fields used by the original CLI:

- `id`, `meeting_type`, `meeting_num`, `doc_type`, `year`
- `page_num`, `is_paginated`
- `md_relpath`, `source_relpath`, `text`

### `pages_fts`

External-content FTS5 table over `pages.text`:

```sql
CREATE VIRTUAL TABLE pages_fts USING fts5(
    text,
    content='pages',
    content_rowid='id',
    tokenize='unicode61 remove_diacritics 2'
);
```

### `documents`

One row per catalog document with declared/indexed page counts, pagination flag, and catalog word count.

### `corpus_meta`

Key/value metadata used by the app and verifier:

- `schema_version`
- `corpus_version`
- `built_at`
- `document_count`
- `indexed_page_count`
- `catalog_page_count`
- `blank_page_count`
- `unpaginated_document_count`
- `source_markdown_bytes`
- `tokenizer`

## Update protocol in the app

1. Fetch `*_latest.json`.
2. Resolve and stream the zip to a temporary file.
3. Verify package SHA-256 against `package_sha256`.
4. Decode zip with CRC verification.
5. Read `manifest.json` and require matching schema/package format.
6. Stream `corpus_index.sqlite` to a staging directory.
7. Verify SQLite SHA-256 against `sqlite_sha256`.
8. Open the staged database read-only and validate schema, corpus version, and page count.
9. Move the current active corpus to backup, move staging into place, and delete backup only after success.
10. If the swap fails, restore the backup.

## Verification commands

```bash
PYTHONPATH=tooling python3 -m andes_pipeline verify data/dist/andes_corpus_<version>.zip
```

The verifier checks zip structure, manifest fields, SQLite hash, `PRAGMA integrity_check`, required tables, metadata/count consistency, and an FTS5 query.
