"""Query the indexed corpus with the same semantics as corpus_md/search_corpus.py."""

from __future__ import annotations

import sqlite3
from pathlib import Path
from typing import Any

from .models import (
    DOC_LABEL_MAP,
    LABEL_MAP,
    DossierExport,
    SearchFilters,
    SearchHit,
    SearchResponse,
    StatsRow,
    StatsSummary,
)


def _connect_readonly(db_path: Path | str) -> sqlite3.Connection:
    path = Path(db_path).resolve()
    conn = sqlite3.connect(f"{path.as_uri()}?mode=ro", uri=True)
    conn.row_factory = sqlite3.Row
    return conn


def _build_where(query: str, filters: SearchFilters | None) -> tuple[str, list[Any]]:
    filters = filters or SearchFilters()
    clauses = ["pages_fts MATCH ?"]
    params: list[Any] = [query]
    if filters.meeting_type:
        clauses.append("p.meeting_type = ?")
        params.append(filters.meeting_type)
    if filters.doc_type:
        clauses.append("p.doc_type = ?")
        params.append(filters.doc_type)
    if filters.from_year is not None:
        clauses.append("p.year >= ?")
        params.append(filters.from_year)
    if filters.to_year is not None:
        clauses.append("p.year <= ?")
        params.append(filters.to_year)
    return " AND ".join(clauses), params


def _hit_from_row(row: sqlite3.Row) -> SearchHit:
    keys = row.keys()
    return SearchHit(
        id=int(row["id"]),
        year=int(row["year"]),
        meeting_type=str(row["meeting_type"]),
        meeting_num=int(row["meeting_num"]),
        doc_type=str(row["doc_type"]),
        page_num=int(row["page_num"]),
        is_paginated=bool(row["is_paginated"]),
        md_relpath=str(row["md_relpath"]),
        source_relpath=str(row["source_relpath"]),
        text=str(row["text"]),
        snippet=str(row["snippet"]) if "snippet" in keys and row["snippet"] is not None else None,
    )


def search(
    db_path: Path | str,
    query: str,
    *,
    filters: SearchFilters | None = None,
    sort: str = "chronological",
    limit: int | None = 20,
) -> SearchResponse:
    if not query.strip():
        raise ValueError("Search query must not be empty.")
    if limit is not None and limit < 0:
        raise ValueError("limit must be >= 0 or None.")

    where, params = _build_where(query, filters)
    conn = _connect_readonly(db_path)
    try:
        total = int(
            conn.execute(
                "SELECT COUNT(*) AS total FROM pages_fts "
                "JOIN pages p ON p.id = pages_fts.rowid WHERE " + where,
                params,
            ).fetchone()["total"]
        )

        order = (
            "bm25(pages_fts)"
            if sort == "relevance"
            else "p.year, p.meeting_type, p.meeting_num, p.doc_type, p.page_num, p.md_relpath"
        )
        sql = (
            "SELECT p.*, snippet(pages_fts, 0, '[', ']', ' ... ', 28) AS snippet "
            "FROM pages_fts JOIN pages p ON p.id = pages_fts.rowid "
            f"WHERE {where} ORDER BY {order}"
        )
        query_params = list(params)
        if limit is not None:
            sql += " LIMIT ?"
            query_params.append(limit)
        rows = conn.execute(sql, query_params).fetchall()
        return SearchResponse(total=total, hits=[_hit_from_row(row) for row in rows])
    finally:
        conn.close()


def stats(
    db_path: Path | str,
    query: str,
    *,
    filters: SearchFilters | None = None,
) -> StatsSummary:
    if not query.strip():
        raise ValueError("Search query must not be empty.")
    where, params = _build_where(query, filters)
    conn = _connect_readonly(db_path)
    try:
        rows = conn.execute(
            "SELECT p.year, p.meeting_type, p.meeting_num, p.doc_type, "
            "COUNT(*) AS hit_pages "
            "FROM pages_fts JOIN pages p ON p.id = pages_fts.rowid "
            f"WHERE {where} "
            "GROUP BY p.year, p.meeting_type, p.meeting_num, p.doc_type "
            "ORDER BY p.year, p.meeting_type, p.meeting_num, p.doc_type",
            params,
        ).fetchall()
    finally:
        conn.close()

    stats_rows = [
        StatsRow(
            year=int(row["year"]),
            meeting_type=str(row["meeting_type"]),
            meeting_num=int(row["meeting_num"]),
            doc_type=str(row["doc_type"]),
            hit_pages=int(row["hit_pages"]),
        )
        for row in rows
    ]
    by_decade: dict[int, int] = {}
    for row in stats_rows:
        decade = (row.year // 10) * 10
        by_decade[decade] = by_decade.get(decade, 0) + row.hit_pages
    top = sorted(stats_rows, key=lambda row: (-row.hit_pages, row.year))[:20]
    return StatsSummary(
        total_pages=sum(row.hit_pages for row in stats_rows),
        document_count=len(stats_rows),
        by_decade=by_decade,
        rows=stats_rows,
        top=top,
    )


def get_metadata(db_path: Path | str) -> dict[str, str]:
    conn = _connect_readonly(db_path)
    try:
        rows = conn.execute("SELECT key, value FROM corpus_meta").fetchall()
        return {str(row["key"]): str(row["value"]) for row in rows}
    finally:
        conn.close()


def get_page(db_path: Path | str, page_id: int) -> SearchHit:
    conn = _connect_readonly(db_path)
    try:
        row = conn.execute("SELECT * FROM pages WHERE id = ?", (page_id,)).fetchone()
        if row is None:
            raise KeyError(f"Page id not found: {page_id}")
        return _hit_from_row(row)
    finally:
        conn.close()


def _filter_summary(filters: SearchFilters) -> str:
    return (
        f"type={filters.meeting_type or 'all'}, "
        f"doc_type={filters.doc_type or 'all'}, "
        f"years={filters.from_year if filters.from_year is not None else 'any'}"
        f"–{filters.to_year if filters.to_year is not None else 'any'}"
    )


def export_dossier(
    db_path: Path | str,
    query: str,
    out_path: Path | str,
    *,
    filters: SearchFilters | None = None,
    limit: int = 0,
) -> DossierExport:
    if limit < 0:
        raise ValueError("limit must be >= 0")
    filters = filters or SearchFilters()
    response = search(
        db_path,
        query,
        filters=filters,
        sort="chronological",
        limit=limit if limit > 0 else None,
    )

    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    total = response.total
    exported = len(response.hits)

    lines = [
        f"# Research Dossier: `{query}`",
        "",
        f"- **Matching pages:** {total:,}"
        + (f" (exported: {exported:,})" if exported < total else ""),
        f"- **Filters:** {_filter_summary(filters)}",
        "",
        "---",
        "",
    ]

    current_doc: tuple[int, str, int, str] | None = None
    for hit in response.hits:
        doc_key = (hit.year, hit.meeting_type, hit.meeting_num, hit.doc_type)
        if doc_key != current_doc:
            current_doc = doc_key
            mtype = LABEL_MAP.get(hit.meeting_type, hit.meeting_type)
            dtype = DOC_LABEL_MAP.get(hit.doc_type, hit.doc_type)
            lines.append(f"## {hit.year} — {hit.meeting_num}º {mtype} ({dtype})")
            lines.append(
                f"*Source:* `{hit.source_relpath}` | *Markdown:* `{hit.md_relpath}`"
            )
            lines.append("")
        unit = "Page" if hit.is_paginated else "Section"
        lines.append(f"### {unit} {hit.page_num}")
        lines.append("")
        lines.append(hit.text.strip())
        lines.append("")
        lines.append("---")
        lines.append("")

    out.write_text("\n".join(lines), encoding="utf-8")
    return DossierExport(
        total_matches=total,
        exported_pages=exported,
        out_path=str(out),
    )
