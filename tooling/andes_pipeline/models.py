"""Data models shared by the mobile corpus builder and query engine."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Mapping

SCHEMA_VERSION = 1
PACKAGE_FORMAT = "andes-corpus-zip-v1"

LABEL_MAP = {
    "conad": "CONAD",
    "conad_extraordinario": "CONAD Extraordinário",
    "congresso": "Congresso",
    "congresso_extraordinario": "Congresso Extraordinário",
}

DOC_LABEL_MAP = {
    "relatorio_final": "Relatório Final",
    "caderno_principal": "Caderno Principal",
    "caderno_anexo": "Caderno Anexo",
}


def format_citation(row: Mapping[str, Any]) -> str:
    """Return the same citation format used by the original CLI."""
    meeting_type = str(row["meeting_type"])
    doc_type = str(row["doc_type"])
    meeting_label = LABEL_MAP.get(meeting_type, meeting_type)
    doc_label = DOC_LABEL_MAP.get(doc_type, doc_type)
    unit = "p." if bool(row["is_paginated"]) else "sec."
    return (
        f"{row['year']} | {row['meeting_num']}º {meeting_label} "
        f"({doc_label}) | {unit} {row['page_num']}"
    )


@dataclass(frozen=True)
class CatalogEntry:
    meeting_type: str
    meeting_num: int
    doc_type: str
    year: int
    declared_pages: int
    md_relpath: str
    source_relpath: str
    word_count: int = 0


@dataclass(frozen=True)
class SearchFilters:
    meeting_type: str | None = None
    doc_type: str | None = None
    from_year: int | None = None
    to_year: int | None = None


@dataclass(frozen=True)
class SearchHit:
    id: int
    year: int
    meeting_type: str
    meeting_num: int
    doc_type: str
    page_num: int
    is_paginated: bool
    md_relpath: str
    source_relpath: str
    text: str
    snippet: str | None = None

    @property
    def citation(self) -> str:
        return format_citation(
            {
                "year": self.year,
                "meeting_type": self.meeting_type,
                "meeting_num": self.meeting_num,
                "doc_type": self.doc_type,
                "page_num": self.page_num,
                "is_paginated": self.is_paginated,
            }
        )


@dataclass(frozen=True)
class SearchResponse:
    total: int
    hits: list[SearchHit] = field(default_factory=list)


@dataclass(frozen=True)
class StatsRow:
    year: int
    meeting_type: str
    meeting_num: int
    doc_type: str
    hit_pages: int


@dataclass(frozen=True)
class StatsSummary:
    total_pages: int
    document_count: int
    by_decade: dict[int, int]
    rows: list[StatsRow]
    top: list[StatsRow]


@dataclass(frozen=True)
class IndexSummary:
    schema_version: int
    corpus_version: str
    built_at: str
    documents: int
    indexed_pages: int
    declared_pages: int
    blank_pages: int
    unpaginated_documents: int
    source_markdown_bytes: int
    sqlite_bytes: int


@dataclass(frozen=True)
class PackageSummary:
    corpus_version: str
    built_at: str
    package_path: str
    checksum_path: str
    latest_manifest_path: str
    sqlite_out_path: str | None
    package_sha256: str
    package_bytes: int
    sqlite_sha256: str
    sqlite_bytes: int
    manifest: dict[str, Any]


@dataclass(frozen=True)
class VerificationReport:
    ok: bool
    errors: list[str]
    manifest: dict[str, Any] | None
    zip_sha256: str | None = None
    sqlite_sha256: str | None = None


@dataclass(frozen=True)
class DossierExport:
    total_matches: int
    exported_pages: int
    out_path: str
