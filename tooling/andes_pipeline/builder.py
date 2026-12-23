"""Build a mobile-ready SQLite FTS5 corpus index."""

from __future__ import annotations

import csv
import hashlib
import re
import sqlite3
import time
from datetime import datetime, timezone
from pathlib import Path

from .models import SCHEMA_VERSION, CatalogEntry, IndexSummary

PAGE_SPLIT_RE = re.compile(r"<!--\s*p\.\s*(\d+)\s*-->\s*\r?\n*")
FRONTMATTER_RE = re.compile(r"^---\r?\n.*?\r?\n---\r?\n*", re.S)
UNPAGINATED_CHUNK_SIZE = 3000

CATALOG_REQUIRED_COLUMNS = {
    "meeting_type",
    "meeting_num",
    "doc_type",
    "year",
    "pages",
    "md_relpath",
    "source_relpath",
}


class MissingCorpusFilesError(FileNotFoundError):
    """Raised when catalog entries reference missing Markdown files."""

    def __init__(self, missing: list[str]):
        self.missing = missing
        preview = ", ".join(missing[:5])
        if len(missing) > 5:
            preview += f", ... ({len(missing)} total)"
        super().__init__(f"Catalog references missing Markdown files: {preview}")


def read_catalog(catalog_path: Path) -> list[CatalogEntry]:
    with open(catalog_path, encoding="utf-8-sig", newline="") as fh:
        reader = csv.DictReader(fh)
        fieldnames = set(reader.fieldnames or [])
        missing_columns = CATALOG_REQUIRED_COLUMNS - fieldnames
        if missing_columns:
            raise ValueError(
                f"Catalog is missing required columns: {sorted(missing_columns)}"
            )
        entries: list[CatalogEntry] = []
        for line_number, row in enumerate(reader, start=2):
            try:
                entries.append(
                    CatalogEntry(
                        meeting_type=row["meeting_type"].strip(),
                        meeting_num=int(row["meeting_num"]),
                        doc_type=row["doc_type"].strip(),
                        year=int(row["year"]),
                        declared_pages=int(row["pages"]),
                        md_relpath=row["md_relpath"].strip(),
                        source_relpath=row["source_relpath"].strip(),
                        word_count=int(row["word_count"]) if row.get("word_count") else 0,
                    )
                )
            except (KeyError, TypeError, ValueError) as exc:
                raise ValueError(
                    f"Invalid catalog row at line {line_number}: {exc}"
                ) from exc
    return entries


def split_markdown_units(
    raw: str,
) -> tuple[list[tuple[int, str, bool]], int, bool]:
    """Split Markdown into the exact page/section units indexed by search_corpus.py.

    Returns ``(units, blank_page_count, is_paginated)`` where each unit is
    ``(page_or_section_number, text, is_paginated)``.
    """
    body = FRONTMATTER_RE.sub("", raw, count=1)
    parts = PAGE_SPLIT_RE.split(body)
    units: list[tuple[int, str, bool]] = []

    if len(parts) > 1:
        marker_count = (len(parts) - 1) // 2
        for index in range(1, len(parts), 2):
            page_num = int(parts[index])
            page_text = parts[index + 1].strip() if index + 1 < len(parts) else ""
            if page_text:
                units.append((page_num, page_text, True))
        return units, marker_count - len(units), True

    chunks = (
        body[offset : offset + UNPAGINATED_CHUNK_SIZE].strip()
        for offset in range(0, len(body), UNPAGINATED_CHUNK_SIZE)
    )
    for section_num, chunk in enumerate(chunks, start=1):
        if chunk:
            units.append((section_num, chunk, False))
    return units, 0, False


def corpus_fingerprint(
    catalog_path: Path, corpus_dir: Path, entries: list[CatalogEntry]
) -> str:
    digest = hashlib.sha256()
    digest.update(catalog_path.read_bytes())
    for entry in entries:
        digest.update(entry.md_relpath.encode("utf-8"))
        digest.update(b"\0")
        with open(corpus_dir / entry.md_relpath, "rb") as fh:
            while chunk := fh.read(1024 * 1024):
                digest.update(chunk)
    return digest.hexdigest()


def _populate_index(
    db_path: Path,
    corpus_dir: Path,
    entries: list[CatalogEntry],
    *,
    schema_version: int,
    corpus_version: str,
    built_at: str,
) -> tuple[int, int, int, int, int, int]:
    conn = sqlite3.connect(db_path)
    cur = conn.cursor()
    try:
        cur.executescript(
            """
            PRAGMA journal_mode = OFF;
            PRAGMA synchronous = OFF;
            PRAGMA temp_store = MEMORY;
            PRAGMA cache_size = -65536;
            CREATE TABLE corpus_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            CREATE TABLE documents (
                id INTEGER PRIMARY KEY,
                year INTEGER NOT NULL,
                meeting_type TEXT NOT NULL,
                meeting_num INTEGER NOT NULL,
                doc_type TEXT NOT NULL,
                md_relpath TEXT NOT NULL UNIQUE,
                source_relpath TEXT NOT NULL,
                declared_pages INTEGER NOT NULL,
                indexed_pages INTEGER NOT NULL,
                is_paginated INTEGER NOT NULL,
                word_count INTEGER NOT NULL
            );
            CREATE TABLE pages (
                id INTEGER PRIMARY KEY,
                meeting_type TEXT NOT NULL,
                meeting_num INTEGER NOT NULL,
                doc_type TEXT NOT NULL,
                year INTEGER NOT NULL,
                page_num INTEGER NOT NULL,
                is_paginated INTEGER NOT NULL,
                md_relpath TEXT NOT NULL,
                source_relpath TEXT NOT NULL,
                text TEXT NOT NULL
            );
            CREATE VIRTUAL TABLE pages_fts USING fts5(
                text,
                content='pages',
                content_rowid='id',
                tokenize='unicode61 remove_diacritics 2'
            );
            CREATE INDEX idx_pages_meta
                ON pages(year, meeting_type, meeting_num, doc_type, page_num);
            CREATE INDEX idx_documents_meta
                ON documents(year, meeting_type, meeting_num, doc_type);
            """
        )

        total_pages = 0
        declared_pages = 0
        blank_pages = 0
        unpaginated_documents = 0
        source_markdown_bytes = 0
        batch: list[tuple[object, ...]] = []

        for entry in entries:
            md_path = corpus_dir / entry.md_relpath
            raw_bytes = md_path.read_bytes()
            source_markdown_bytes += len(raw_bytes)
            raw = raw_bytes.decode("utf-8")
            units, blank, is_paginated = split_markdown_units(raw)
            declared_pages += entry.declared_pages
            blank_pages += blank

            if not is_paginated:
                unpaginated_documents += 1

            cur.execute(
                """
                INSERT INTO documents(
                    year, meeting_type, meeting_num, doc_type, md_relpath,
                    source_relpath, declared_pages, indexed_pages,
                    is_paginated, word_count
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    entry.year,
                    entry.meeting_type,
                    entry.meeting_num,
                    entry.doc_type,
                    entry.md_relpath,
                    entry.source_relpath,
                    entry.declared_pages,
                    len(units),
                    1 if is_paginated else 0,
                    entry.word_count,
                ),
            )

            for page_num, page_text, unit_is_paginated in units:
                batch.append(
                    (
                        entry.meeting_type,
                        entry.meeting_num,
                        entry.doc_type,
                        entry.year,
                        page_num,
                        1 if unit_is_paginated else 0,
                        entry.md_relpath,
                        entry.source_relpath,
                        page_text,
                    )
                )

            if len(batch) >= 2000:
                cur.executemany(
                    """
                    INSERT INTO pages(
                        meeting_type, meeting_num, doc_type, year, page_num,
                        is_paginated, md_relpath, source_relpath, text
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    batch,
                )
                total_pages += len(batch)
                batch.clear()

        if batch:
            cur.executemany(
                """
                INSERT INTO pages(
                    meeting_type, meeting_num, doc_type, year, page_num,
                    is_paginated, md_relpath, source_relpath, text
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                batch,
            )
            total_pages += len(batch)

        meta = {
            "schema_version": str(schema_version),
            "corpus_version": corpus_version,
            "built_at": built_at,
            "document_count": str(len(entries)),
            "indexed_page_count": str(total_pages),
            "catalog_page_count": str(declared_pages),
            "blank_page_count": str(blank_pages),
            "unpaginated_document_count": str(unpaginated_documents),
            "source_markdown_bytes": str(source_markdown_bytes),
            "tokenizer": "unicode61 remove_diacritics 2",
        }
        cur.executemany(
            "INSERT INTO corpus_meta(key, value) VALUES (?, ?)", meta.items()
        )
        cur.execute("INSERT INTO pages_fts(pages_fts) VALUES('rebuild')")
        cur.execute("INSERT INTO pages_fts(pages_fts) VALUES('optimize')")
        conn.commit()
        cur.execute("VACUUM")
        conn.commit()

        return (
            total_pages,
            declared_pages,
            blank_pages,
            unpaginated_documents,
            source_markdown_bytes,
            len(entries),
        )
    finally:
        conn.close()


def build_index(
    corpus_dir: Path | str,
    output_db: Path | str,
    *,
    catalog_path: Path | str | None = None,
    corpus_version: str | None = None,
    built_at: str | None = None,
) -> IndexSummary:
    """Build an atomic mobile-ready FTS5 database from ``catalog.csv`` and Markdown."""
    started = time.time()
    corpus_root = Path(corpus_dir).resolve()
    catalog = Path(catalog_path).resolve() if catalog_path else corpus_root / "catalog.csv"
    output = Path(output_db).resolve()

    entries = read_catalog(catalog)
    missing = [e.md_relpath for e in entries if not (corpus_root / e.md_relpath).exists()]
    if missing:
        raise MissingCorpusFilesError(missing)

    if corpus_version is None:
        fingerprint = corpus_fingerprint(catalog, corpus_root, entries)
        max_year = max((entry.year for entry in entries), default=0)
        corpus_version = f"{max_year}.{fingerprint[:12]}"
    if built_at is None:
        built_at = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace(
            "+00:00", "Z"
        )

    output.parent.mkdir(parents=True, exist_ok=True)
    temp_db = output.with_name(output.name + ".tmp")
    temp_db.unlink(missing_ok=True)

    try:
        counts = _populate_index(
            temp_db,
            corpus_root,
            entries,
            schema_version=SCHEMA_VERSION,
            corpus_version=corpus_version,
            built_at=built_at,
        )
        temp_db.replace(output)
    except Exception:
        temp_db.unlink(missing_ok=True)
        raise

    (
        total_pages,
        declared_pages,
        blank_pages,
        unpaginated_documents,
        source_markdown_bytes,
        document_count,
    ) = counts

    elapsed = time.time() - started
    print(
        f"Indexed {total_pages:,} pages across {document_count} documents "
        f"in {elapsed:.1f}s -> {output.name} "
        f"({output.stat().st_size / 1024 / 1024:.1f} MB)"
    )
    if unpaginated_documents:
        print(
            f"WARNING: {unpaginated_documents} document(s) were indexed as "
            "unpaginated sections instead of pages."
        )

    return IndexSummary(
        schema_version=SCHEMA_VERSION,
        corpus_version=corpus_version,
        built_at=built_at,
        documents=document_count,
        indexed_pages=total_pages,
        declared_pages=declared_pages,
        blank_pages=blank_pages,
        unpaginated_documents=unpaginated_documents,
        source_markdown_bytes=source_markdown_bytes,
        sqlite_bytes=output.stat().st_size,
    )
