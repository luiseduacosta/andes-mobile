"""Parity checks against the untouched corpus_md/search_corpus.py index."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from andes_pipeline import SearchFilters, build_index, search, stats

REPO_ROOT = Path(__file__).resolve().parents[1]
CORPUS_DIR = REPO_ROOT.parent / "corpus_md"
LEGACY_DB = CORPUS_DIR / "corpus_index.sqlite"
LEGACY_SCRIPT = CORPUS_DIR / "search_corpus.py"


@unittest.skipUnless(
    LEGACY_DB.exists() and LEGACY_SCRIPT.exists(),
    "Original corpus_md index or script is not available",
)
class LegacyParityTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmp = tempfile.TemporaryDirectory()
        cls.new_db = Path(cls.tmp.name) / "corpus_index.sqlite"
        cls.summary = build_index(CORPUS_DIR, cls.new_db)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.tmp.cleanup()

    def test_index_counts_match_legacy(self) -> None:
        legacy = search(LEGACY_DB, "sindicato").total
        rebuilt = search(self.new_db, "sindicato").total
        self.assertEqual(rebuilt, legacy)
        self.assertEqual(self.summary.documents, 143)
        self.assertEqual(self.summary.indexed_pages, 33310)

    def test_representative_queries_match_legacy(self) -> None:
        cases = [
            ("sindicato", SearchFilters()),
            ("sindicato AND universidade", SearchFilters()),
            ('"autonomia universitaria"', SearchFilters()),
            ("educacao AND (deliberacao OR resolucao)", SearchFilters()),
            ("feminis*", SearchFilters()),
            (
                "sindicato",
                SearchFilters(
                    meeting_type="conad",
                    doc_type="relatorio_final",
                    from_year=2000,
                    to_year=2010,
                ),
            ),
            (
                "greve",
                SearchFilters(from_year=2015, doc_type="caderno_principal"),
            ),
        ]
        for query, filters in cases:
            with self.subTest(query=query, filters=filters):
                old = search(
                    LEGACY_DB,
                    query,
                    filters=filters,
                    sort="chronological",
                    limit=10,
                )
                new = search(
                    self.new_db,
                    query,
                    filters=filters,
                    sort="chronological",
                    limit=10,
                )
                self.assertEqual(new.total, old.total)
                self.assertEqual(
                    [hit.id for hit in new.hits],
                    [hit.id for hit in old.hits],
                )

    def test_stats_match_legacy(self) -> None:
        queries = ["sindicato", "universidade AND sindicato", "feminis*"]
        for query in queries:
            with self.subTest(query=query):
                old = stats(LEGACY_DB, query)
                new = stats(self.new_db, query)
                self.assertEqual(new.total_pages, old.total_pages)
                self.assertEqual(new.document_count, old.document_count)
                self.assertEqual(new.by_decade, old.by_decade)
                self.assertEqual(
                    [(r.year, r.meeting_num, r.doc_type, r.hit_pages) for r in new.top],
                    [(r.year, r.meeting_num, r.doc_type, r.hit_pages) for r in old.top],
                )


if __name__ == "__main__":
    unittest.main()
