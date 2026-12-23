"""Unit tests for the mobile corpus builder, engine, and package verifier."""

from __future__ import annotations

import csv
import json
import tempfile
import unittest
import zipfile
from pathlib import Path

from andes_pipeline import (
    MissingCorpusFilesError,
    SearchFilters,
    build_index,
    build_package,
    export_dossier,
    get_metadata,
    get_page,
    search,
    stats,
    verify_package,
)

CATALOG_FIELDS = [
    "meeting_type",
    "meeting_num",
    "doc_type",
    "year",
    "pages",
    "word_count",
    "md_size_kb",
    "source_relpath",
    "md_relpath",
    "header_snippet",
]

DOC_1 = """---
title: Documento de teste
year: 1990
---

<!-- p. 1 -->
A Educação superior é tema central do sindicato dos docentes.
Também discutimos a universidade pública.

<!-- p. 2 -->

<!-- p. 3 -->
A universidade pública e a autonomia universitária foram debatidas.
"""


def write_fixture(root: Path) -> tuple[Path, Path]:
    corpus = root / "corpus"
    docs = corpus / "docs"
    docs.mkdir(parents=True)
    (docs / "doc1.md").write_text(DOC_1, encoding="utf-8")

    filler = ("sindicato " * 300) + (" " * 400) + "fronteira universidade"
    (docs / "doc2.md").write_text(filler, encoding="utf-8")

    catalog = corpus / "catalog.csv"
    with open(catalog, "w", encoding="utf-8", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=CATALOG_FIELDS)
        writer.writeheader()
        writer.writerow(
            {
                "meeting_type": "conad",
                "meeting_num": "1",
                "doc_type": "relatorio_final",
                "year": "1990",
                "pages": "3",
                "word_count": "50",
                "md_size_kb": "1.0",
                "source_relpath": "Conads/01.pdf",
                "md_relpath": "docs/doc1.md",
                "header_snippet": "teste",
            }
        )
        writer.writerow(
            {
                "meeting_type": "congresso",
                "meeting_num": "2",
                "doc_type": "caderno_principal",
                "year": "2001",
                "pages": "4",
                "word_count": "500",
                "md_size_kb": "4.0",
                "source_relpath": "Congressos/02.pdf",
                "md_relpath": "docs/doc2.md",
                "header_snippet": "sem marcadores",
            }
        )
    return corpus, catalog


class PipelineTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.corpus, self.catalog = write_fixture(self.root)
        self.db = self.root / "out" / "corpus_index.sqlite"

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_build_index_tracks_pages_sections_and_metadata(self) -> None:
        summary = build_index(self.corpus, self.db)
        self.assertEqual(summary.documents, 2)
        self.assertEqual(summary.declared_pages, 7)
        self.assertEqual(summary.blank_pages, 1)
        self.assertEqual(summary.unpaginated_documents, 1)
        self.assertEqual(summary.indexed_pages, 4)
        self.assertTrue(summary.corpus_version.startswith("2001."))
        self.assertTrue(self.db.exists())

        meta = get_metadata(self.db)
        self.assertEqual(meta["schema_version"], "1")
        self.assertEqual(meta["document_count"], "2")
        self.assertEqual(meta["indexed_page_count"], "4")
        self.assertEqual(meta["blank_page_count"], "1")

    def test_search_accent_prefix_boolean_and_filters(self) -> None:
        build_index(self.corpus, self.db)

        response = search(self.db, "educacao")
        self.assertEqual(response.total, 1)
        hit = response.hits[0]
        self.assertEqual(hit.page_num, 1)
        self.assertIn("[Educação]", hit.snippet or "")
        self.assertIn("p. 1", hit.citation)

        self.assertEqual(search(self.db, "sindicato").total, 2)
        self.assertEqual(search(self.db, '"educacao superior"').total, 1)
        self.assertEqual(search(self.db, "autonomia AND universidade").total, 1)
        self.assertEqual(search(self.db, "fronteira").total, 1)

        filtered = search(
            self.db,
            "sindicato",
            filters=SearchFilters(meeting_type="conad", doc_type="relatorio_final"),
        )
        self.assertEqual(filtered.total, 1)
        self.assertEqual(filtered.hits[0].year, 1990)

        by_year = search(
            self.db,
            "sindicato",
            filters=SearchFilters(from_year=2000, to_year=2001),
        )
        self.assertEqual(by_year.total, 1)
        self.assertEqual(by_year.hits[0].year, 2001)

    def test_stats_page_lookup_and_dossier(self) -> None:
        build_index(self.corpus, self.db)
        summary = stats(self.db, "sindicato")
        self.assertEqual(summary.total_pages, 2)
        self.assertEqual(summary.document_count, 2)
        self.assertEqual(summary.by_decade, {1990: 1, 2000: 1})

        page = get_page(self.db, 1)
        self.assertEqual(page.page_num, 1)
        self.assertIn("Educação", page.text)

        out = self.root / "dossier.md"
        result = export_dossier(self.db, "sindicato", out, limit=1)
        self.assertEqual(result.total_matches, 2)
        self.assertEqual(result.exported_pages, 1)
        content = out.read_text(encoding="utf-8")
        self.assertIn("**Matching pages:** 2 (exported: 1)", content)
        self.assertIn("### Page 1", content)

    def test_missing_markdown_does_not_destroy_existing_index(self) -> None:
        extra = "docs/missing.md"
        with open(self.catalog, "a", encoding="utf-8", newline="") as fh:
            writer = csv.writer(fh)
            writer.writerow(
                [
                    "conad",
                    "3",
                    "relatorio_final",
                    "1991",
                    "1",
                    "10",
                    "0.1",
                    "Conads/03.pdf",
                    extra,
                    "missing",
                ]
            )
        self.db.parent.mkdir(parents=True, exist_ok=True)
        self.db.write_bytes(b"sentinel")

        with self.assertRaises(MissingCorpusFilesError) as ctx:
            build_index(self.corpus, self.db)
        self.assertIn(extra, ctx.exception.missing)
        self.assertEqual(self.db.read_bytes(), b"sentinel")

    def test_package_build_verify_and_tamper_detection(self) -> None:
        out_dir = self.root / "dist"
        sqlite_out = self.root / "work" / "corpus_index.sqlite"
        package = build_package(
            self.corpus,
            out_dir,
            name="fixture_corpus",
            sqlite_out=sqlite_out,
        )
        self.assertTrue(Path(package.package_path).exists())
        self.assertTrue(Path(package.checksum_path).exists())
        self.assertTrue(Path(package.latest_manifest_path).exists())
        self.assertTrue(sqlite_out.exists())
        checksum = Path(package.checksum_path).read_text(encoding="utf-8").split()[0]
        self.assertEqual(checksum, package.package_sha256)
        self.assertNotEqual(package.package_sha256, package.sqlite_sha256)

        latest = json.loads(Path(package.latest_manifest_path).read_text(encoding="utf-8"))
        self.assertEqual(latest["package_file"], Path(package.package_path).name)
        self.assertEqual(latest["package_sha256"], package.package_sha256)

        report = verify_package(package.package_path)
        self.assertTrue(report.ok, report.errors)
        self.assertEqual(report.manifest["document_count"], 2)

        tampered = out_dir / "tampered.zip"
        with zipfile.ZipFile(package.package_path) as src, zipfile.ZipFile(
            tampered, "w", zipfile.ZIP_DEFLATED
        ) as dst:
            for item in src.infolist():
                data = src.read(item.filename)
                if item.filename == "manifest.json":
                    manifest = json.loads(data.decode("utf-8"))
                    manifest["sqlite_sha256"] = "0" * 64
                    data = json.dumps(manifest).encode("utf-8")
                dst.writestr(item.filename, data)

        bad = verify_package(tampered)
        self.assertFalse(bad.ok)
        self.assertTrue(any("SQLite SHA-256" in error for error in bad.errors))


if __name__ == "__main__":
    unittest.main()
