"""ANDES-SN mobile corpus pipeline: build, verify, and query offline corpus packages."""

from .builder import MissingCorpusFilesError, build_index, read_catalog
from .engine import export_dossier, get_metadata, get_page, search, stats
from .models import (
    PACKAGE_FORMAT,
    SCHEMA_VERSION,
    CatalogEntry,
    DossierExport,
    IndexSummary,
    PackageSummary,
    SearchFilters,
    SearchHit,
    SearchResponse,
    StatsRow,
    StatsSummary,
    VerificationReport,
)
from .package_builder import build_package, verify_package

__all__ = [
    "PACKAGE_FORMAT",
    "SCHEMA_VERSION",
    "CatalogEntry",
    "DossierExport",
    "IndexSummary",
    "MissingCorpusFilesError",
    "PackageSummary",
    "SearchFilters",
    "SearchHit",
    "SearchResponse",
    "StatsRow",
    "StatsSummary",
    "VerificationReport",
    "build_index",
    "build_package",
    "export_dossier",
    "get_metadata",
    "get_page",
    "read_catalog",
    "search",
    "stats",
    "verify_package",
]
