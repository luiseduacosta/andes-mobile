"""Create and verify versioned mobile corpus packages."""

from __future__ import annotations

import hashlib
import json
import shutil
import sqlite3
import tempfile
import zipfile
from pathlib import Path
from typing import Any

from .builder import build_index
from .models import (
    PACKAGE_FORMAT,
    SCHEMA_VERSION,
    PackageSummary,
    VerificationReport,
)

REQUIRED_ZIP_ENTRIES = {"corpus_index.sqlite", "manifest.json"}


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        while chunk := fh.read(1024 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


def build_package(
    corpus_dir: Path | str,
    output_dir: Path | str,
    *,
    name: str = "andes_corpus",
    catalog_path: Path | str | None = None,
    corpus_version: str | None = None,
    compresslevel: int = 6,
    sqlite_out: Path | str | None = None,
) -> PackageSummary:
    """Build a zip containing ``corpus_index.sqlite`` and ``manifest.json``."""
    corpus_root = Path(corpus_dir).resolve()
    out_dir = Path(output_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix=".andes-package-", dir=out_dir) as tmp:
        work = Path(tmp)
        db_path = work / "corpus_index.sqlite"
        summary = build_index(
            corpus_root,
            db_path,
            catalog_path=catalog_path,
            corpus_version=corpus_version,
        )
        sqlite_bytes = db_path.stat().st_size
        sqlite_sha = sha256_file(db_path)

        manifest: dict[str, Any] = {
            "schema_version": SCHEMA_VERSION,
            "package_format": PACKAGE_FORMAT,
            "corpus_version": summary.corpus_version,
            "built_at": summary.built_at,
            "document_count": summary.documents,
            "indexed_page_count": summary.indexed_pages,
            "catalog_page_count": summary.declared_pages,
            "blank_page_count": summary.blank_pages,
            "unpaginated_document_count": summary.unpaginated_documents,
            "source_markdown_bytes": summary.source_markdown_bytes,
            "sqlite_file": "corpus_index.sqlite",
            "sqlite_bytes": sqlite_bytes,
            "sqlite_sha256": sqlite_sha,
        }
        manifest_path = work / "manifest.json"
        manifest_path.write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )

        package_filename = f"{name}_{summary.corpus_version}.zip"
        package_path = out_dir / package_filename
        with zipfile.ZipFile(
            package_path,
            mode="w",
            compression=zipfile.ZIP_DEFLATED,
            compresslevel=compresslevel,
        ) as zf:
            zf.write(db_path, arcname="corpus_index.sqlite")
            zf.write(manifest_path, arcname="manifest.json")

        package_sha = sha256_file(package_path)
        package_bytes = package_path.stat().st_size
        checksum_path = out_dir / f"{package_filename}.sha256"
        checksum_path.write_text(
            f"{package_sha}  {package_filename}\n", encoding="utf-8"
        )

        latest = {
            "schema_version": SCHEMA_VERSION,
            "corpus_version": summary.corpus_version,
            "built_at": summary.built_at,
            "package_file": package_filename,
            "package_bytes": package_bytes,
            "package_sha256": package_sha,
            "document_count": summary.documents,
            "indexed_page_count": summary.indexed_pages,
        }
        latest_path = out_dir / f"{name}_latest.json"
        latest_path.write_text(
            json.dumps(latest, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )

        sqlite_out_path: str | None = None
        if sqlite_out:
            target = Path(sqlite_out).resolve()
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(db_path, target)
            sqlite_out_path = str(target)

        return PackageSummary(
            corpus_version=summary.corpus_version,
            built_at=summary.built_at,
            package_path=str(package_path),
            checksum_path=str(checksum_path),
            latest_manifest_path=str(latest_path),
            sqlite_out_path=sqlite_out_path,
            package_sha256=package_sha,
            package_bytes=package_bytes,
            sqlite_sha256=sqlite_sha,
            sqlite_bytes=sqlite_bytes,
            manifest=manifest,
        )


def verify_package(
    package_path: Path | str, *, expected_sha256: str | None = None
) -> VerificationReport:
    """Validate zip contents, hashes, SQLite integrity, and manifest counts."""
    package = Path(package_path).resolve()
    errors: list[str] = []
    manifest: dict[str, Any] | None = None
    sqlite_sha: str | None = None

    if not package.exists():
        return VerificationReport(False, [f"Package not found: {package}"], None)

    zip_sha = sha256_file(package)
    if expected_sha256 and zip_sha.lower() != expected_sha256.lower():
        errors.append("Package SHA-256 does not match the expected checksum.")

    try:
        with zipfile.ZipFile(package) as zf:
            names = zf.namelist()
            if len(names) != len(set(names)):
                errors.append("Package contains duplicate zip entries.")
            missing = REQUIRED_ZIP_ENTRIES - set(names)
            if missing:
                errors.append(f"Package is missing entries: {sorted(missing)}")
                return VerificationReport(False, errors, None, zip_sha, None)

            try:
                manifest = json.loads(zf.read("manifest.json").decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                errors.append(f"Invalid manifest.json: {exc}")
                return VerificationReport(False, errors, None, zip_sha, None)

            if manifest.get("schema_version") != SCHEMA_VERSION:
                errors.append(
                    "Unsupported manifest schema_version: "
                    f"{manifest.get('schema_version')!r}"
                )
            if manifest.get("package_format") != PACKAGE_FORMAT:
                errors.append(
                    f"Unexpected package_format: {manifest.get('package_format')!r}"
                )

            with tempfile.TemporaryDirectory(prefix=".andes-verify-") as tmp:
                sqlite_path = Path(tmp) / "corpus_index.sqlite"
                with zf.open("corpus_index.sqlite") as src, open(
                    sqlite_path, "wb"
                ) as dst:
                    shutil.copyfileobj(src, dst, length=1024 * 1024)

                sqlite_sha = sha256_file(sqlite_path)
                expected_sqlite_sha = manifest.get("sqlite_sha256")
                if not expected_sqlite_sha:
                    errors.append("Manifest is missing sqlite_sha256.")
                elif sqlite_sha.lower() != str(expected_sqlite_sha).lower():
                    errors.append("SQLite SHA-256 does not match manifest.")

                try:
                    conn = sqlite3.connect(
                        f"{sqlite_path.resolve().as_uri()}?mode=ro", uri=True
                    )
                    try:
                        integrity = conn.execute("PRAGMA integrity_check").fetchone()[0]
                        if integrity != "ok":
                            errors.append(f"SQLite integrity_check failed: {integrity}")

                        objects = {
                            row[0]
                            for row in conn.execute(
                                "SELECT name FROM sqlite_master "
                                "WHERE type IN ('table', 'view')"
                            )
                        }
                        needed = {"pages", "pages_fts", "documents", "corpus_meta"}
                        if not needed.issubset(objects):
                            errors.append(
                                f"SQLite is missing required objects: "
                                f"{sorted(needed - objects)}"
                            )

                        page_count = conn.execute(
                            "SELECT COUNT(*) FROM pages"
                        ).fetchone()[0]
                        doc_count = conn.execute(
                            "SELECT COUNT(*) FROM documents"
                        ).fetchone()[0]
                        meta = dict(conn.execute("SELECT key, value FROM corpus_meta"))
                        if page_count != manifest.get("indexed_page_count"):
                            errors.append(
                                f"Manifest indexed_page_count={manifest.get('indexed_page_count')!r} "
                                f"does not match SQLite pages={page_count}."
                            )
                        if doc_count != manifest.get("document_count"):
                            errors.append(
                                f"Manifest document_count={manifest.get('document_count')!r} "
                                f"does not match SQLite documents={doc_count}."
                            )
                        if meta.get("corpus_version") != manifest.get("corpus_version"):
                            errors.append("Manifest and SQLite corpus_version differ.")
                        if meta.get("schema_version") != str(SCHEMA_VERSION):
                            errors.append("SQLite schema_version is incompatible.")

                        # Exercise FTS5 to ensure the virtual table is readable.
                        conn.execute(
                            "SELECT COUNT(*) FROM pages_fts WHERE pages_fts MATCH 'sindicato'"
                        ).fetchone()
                    finally:
                        conn.close()
                except sqlite3.Error as exc:
                    errors.append(f"SQLite validation error: {exc}")
    except zipfile.BadZipFile as exc:
        errors.append(f"Not a valid zip package: {exc}")

    return VerificationReport(
        ok=not errors,
        errors=errors,
        manifest=manifest,
        zip_sha256=zip_sha,
        sqlite_sha256=sqlite_sha,
    )
