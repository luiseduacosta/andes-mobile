"""Command-line interface for building and querying mobile corpus packages."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from .builder import build_index
from .engine import export_dossier, get_metadata, search, stats
from .models import (
    DOC_LABEL_MAP,
    LABEL_MAP,
    SearchFilters,
    StatsSummary,
)
from .package_builder import build_package, verify_package

MEETING_TYPES = [
    "conad",
    "conad_extraordinario",
    "congresso",
    "congresso_extraordinario",
]
DOC_TYPES = ["relatorio_final", "caderno_principal", "caderno_anexo"]


def _add_filters(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--type", choices=MEETING_TYPES)
    parser.add_argument("--doc-type", choices=DOC_TYPES)
    parser.add_argument("--from-year", type=int)
    parser.add_argument("--to-year", type=int)


def _filters_from_args(args: argparse.Namespace) -> SearchFilters:
    if (
        args.from_year is not None
        and args.to_year is not None
        and args.from_year > args.to_year
    ):
        raise ValueError("--from-year cannot be greater than --to-year")
    return SearchFilters(
        meeting_type=args.type,
        doc_type=args.doc_type,
        from_year=args.from_year,
        to_year=args.to_year,
    )


def _print_stats(summary: StatsSummary, query: str) -> None:
    print(f"Query: {query}")
    print(
        f"Total matching pages: {summary.total_pages:,} "
        f"across {summary.document_count} documents\n"
    )
    if not summary.rows:
        return
    print("By decade:")
    max_value = max(summary.by_decade.values())
    for decade in sorted(summary.by_decade):
        count = summary.by_decade[decade]
        bar = "#" * min(40, max(1, count * 40 // max_value))
        print(f"  {decade}s: {count:4d} pages  {bar}")
    print("\nTop meetings by matching pages:")
    for row in summary.top:
        mtype = LABEL_MAP.get(row.meeting_type, row.meeting_type)
        dtype = DOC_LABEL_MAP.get(row.doc_type, row.doc_type)
        print(
            f"  {row.year} | {row.meeting_num:02d}º {mtype} "
            f"({dtype}): {row.hit_pages} pages"
        )


def _cmd_build(args: argparse.Namespace) -> int:
    if args.sqlite_out:
        summary = build_index(
            args.corpus,
            args.sqlite_out,
            catalog_path=args.catalog,
            corpus_version=args.version,
        )
        print(f"SQLite index ready -> {summary.sqlite_bytes / 1024 / 1024:.1f} MB")
        return 0

    package = build_package(
        args.corpus,
        args.out,
        name=args.name,
        catalog_path=args.catalog,
        corpus_version=args.version,
        compresslevel=args.compress_level,
        sqlite_out=args.keep_sqlite,
    )
    print(
        f"Package: {package.package_path} "
        f"({package.package_bytes / 1024 / 1024:.1f} MB)"
    )
    print(f"Version: {package.corpus_version}")
    print(f"SHA-256: {package.package_sha256}")
    print(f"Latest manifest: {package.latest_manifest_path}")
    if package.sqlite_out_path:
        print(f"Uncompressed SQLite: {package.sqlite_out_path}")
    if not args.no_verify:
        report = verify_package(
            package.package_path, expected_sha256=package.package_sha256
        )
        if not report.ok:
            for error in report.errors:
                print(f"VERIFY ERROR: {error}", file=sys.stderr)
            return 1
        print("Package verification: OK")
    return 0


def _cmd_verify(args: argparse.Namespace) -> int:
    report = verify_package(args.package, expected_sha256=args.sha256)
    if report.ok:
        manifest = report.manifest or {}
        print(
            f"OK | version={manifest.get('corpus_version')} "
            f"documents={manifest.get('document_count')} "
            f"pages={manifest.get('indexed_page_count')}"
        )
        return 0
    for error in report.errors:
        print(f"ERROR: {error}", file=sys.stderr)
    return 1


def _cmd_inspect(args: argparse.Namespace) -> int:
    meta = get_metadata(args.db)
    print(json.dumps(meta, ensure_ascii=False, indent=2, sort_keys=True))
    return 0


def _cmd_search(args: argparse.Namespace) -> int:
    filters = _filters_from_args(args)
    response = search(
        args.db,
        args.query,
        filters=filters,
        sort=args.sort,
        limit=args.limit,
    )
    print(
        f"Query: {args.query} | Total matching pages: {response.total:,} "
        f"(showing {len(response.hits)})\n"
    )
    for hit in response.hits:
        snippet = " ".join((hit.snippet or "").split())
        print(f"• {hit.citation}")
        print(f"  {snippet}\n")
    return 0


def _cmd_stats(args: argparse.Namespace) -> int:
    filters = _filters_from_args(args)
    summary = stats(args.db, args.query, filters=filters)
    _print_stats(summary, args.query)
    return 0


def _cmd_dossier(args: argparse.Namespace) -> int:
    filters = _filters_from_args(args)
    result = export_dossier(
        args.db,
        args.query,
        args.out,
        filters=filters,
        limit=args.limit,
    )
    if result.exported_pages < result.total_matches:
        print(
            f"Wrote dossier with {result.exported_pages:,} of "
            f"{result.total_matches:,} matching pages -> {result.out_path}"
        )
    else:
        print(
            f"Wrote dossier with {result.exported_pages:,} pages -> "
            f"{result.out_path}"
        )
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="andes-mobile",
        description="Build, verify, and query offline ANDES-SN mobile corpus packages.",
    )
    sub = parser.add_subparsers(dest="cmd", required=True)

    build = sub.add_parser("build", help="Build a mobile corpus package")
    build.add_argument("--corpus", required=True, help="Path to corpus_md")
    build.add_argument("--out", required=True, help="Output directory for package files")
    build.add_argument("--catalog", help="Optional path to catalog.csv")
    build.add_argument("--name", default="andes_corpus", help="Package filename prefix")
    build.add_argument("--version", help="Override computed corpus version")
    build.add_argument(
        "--compress-level",
        type=int,
        default=6,
        choices=range(0, 10),
        help="ZIP deflate compression level (0-9)",
    )
    build.add_argument(
        "--keep-sqlite",
        help="Also write an uncompressed SQLite copy to this path",
    )
    build.add_argument(
        "--sqlite-out",
        help="Build only an SQLite index at this path (no zip package)",
    )
    build.add_argument(
        "--no-verify",
        action="store_true",
        help="Skip post-build package verification",
    )
    build.set_defaults(func=_cmd_build)

    verify = sub.add_parser("verify", help="Verify a package zip")
    verify.add_argument("package")
    verify.add_argument("--sha256", help="Optional expected package SHA-256")
    verify.set_defaults(func=_cmd_verify)

    inspect = sub.add_parser("inspect", help="Show corpus metadata from a SQLite index")
    inspect.add_argument("db")
    inspect.set_defaults(func=_cmd_inspect)

    search_p = sub.add_parser("search", help="Search an indexed corpus")
    search_p.add_argument("db")
    search_p.add_argument("query")
    _add_filters(search_p)
    search_p.add_argument(
        "--sort", choices=["chronological", "relevance"], default="chronological"
    )
    search_p.add_argument("--limit", type=int, default=20)
    search_p.set_defaults(func=_cmd_search)

    stats_p = sub.add_parser("stats", help="Show statistics for a query")
    stats_p.add_argument("db")
    stats_p.add_argument("query")
    _add_filters(stats_p)
    stats_p.set_defaults(func=_cmd_stats)

    dossier_p = sub.add_parser("dossier", help="Export matching pages as Markdown")
    dossier_p.add_argument("db")
    dossier_p.add_argument("query")
    dossier_p.add_argument("--out", required=True)
    _add_filters(dossier_p)
    dossier_p.add_argument("--limit", type=int, default=0)
    dossier_p.set_defaults(func=_cmd_dossier)
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        if getattr(args, "limit", 0) is not None and getattr(args, "limit", 0) < 0:
            parser.error("--limit must be >= 0")
        return int(args.func(args))
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2
    except FileNotFoundError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2
