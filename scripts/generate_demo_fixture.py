#!/usr/bin/env python3
"""Generate the small synthetic corpus bundled with the mobile app."""

from __future__ import annotations

import csv
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
TOOLING_DIR = REPO_ROOT / "tooling"
if str(TOOLING_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLING_DIR))

from andes_pipeline import build_index  # noqa: E402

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

DOCUMENTS = [
    {
        "meeting_type": "conad",
        "meeting_num": 1,
        "doc_type": "relatorio_final",
        "year": 1981,
        "source_relpath": "Conads/01_conad_demo.pdf",
        "md_relpath": "docs/1981_01_conad.md",
        "body": """---
title: "Relatório Final de Demonstração — 1º CONAD"
demo: true
---

<!-- p. 1 -->
A ANDES-SN é uma entidade sindical de docentes do ensino superior.
O sindicato dos professores universitários debateu a universidade pública
e a defesa da educação gratuita e de qualidade.

<!-- p. 2 -->
A assembleia aprovou uma deliberação sobre autonomia universitária.
As professoras e os professores reafirmaram a importância da greve como
instrumento de luta e da organização sindical democrática.
""",
    },
    {
        "meeting_type": "congresso",
        "meeting_num": 10,
        "doc_type": "caderno_principal",
        "year": 2004,
        "source_relpath": "Congressos/10_congresso_demo.pdf",
        "md_relpath": "docs/2004_10_congresso.md",
        "body": """---
title: "Caderno de Textos de Demonstração — 10º Congresso"
demo: true
---

<!-- p. 1 -->
O caderno reúne propostas sobre universidade, trabalho docente e
financiamento público. O ensino superior deve ser compreendido como
direito social e não como mercadoria.

<!-- p. 2 -->
Os debates incluíram gênero e trabalho docente, com propostas das
organizações feministas e dos coletivos de mulheres da comunidade acadêmica.
""",
    },
    {
        "meeting_type": "conad_extraordinario",
        "meeting_num": 3,
        "doc_type": "relatorio_final",
        "year": 2020,
        "source_relpath": "Conads_extraordinarios/03_conad_demo.pdf",
        "md_relpath": "docs/2020_03_conad_extraordinario.md",
        "body": """---
title: "Relatório Final de Demonstração — 3º CONAD Extraordinário"
demo: true
---

<!-- p. 1 -->
O encontro extraordinário reuniu seções sindicais de todo o país em
formato remoto. A pauta destacou a defesa da universidade pública,
da carreira docente e da negociação coletiva.

<!-- p. 2 -->
A plenária aprovou resoluções sobre educação, ciência e tecnologia,
além de moções de solidariedade às lutas dos trabalhadores da educação.
""",
    },
]


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="andes-demo-") as tmp:
        corpus = Path(tmp) / "corpus"
        docs = corpus / "docs"
        docs.mkdir(parents=True)
        rows = []
        for doc in DOCUMENTS:
            path = corpus / doc["md_relpath"]
            path.write_text(doc["body"], encoding="utf-8")
            pages = doc["body"].count("<!-- p.")
            rows.append(
                {
                    "meeting_type": doc["meeting_type"],
                    "meeting_num": doc["meeting_num"],
                    "doc_type": doc["doc_type"],
                    "year": doc["year"],
                    "pages": pages,
                    "word_count": len(doc["body"].split()),
                    "md_size_kb": f"{len(doc['body'].encode('utf-8')) / 1024:.1f}",
                    "source_relpath": doc["source_relpath"],
                    "md_relpath": doc["md_relpath"],
                    "header_snippet": "Documento sintético de demonstração",
                }
            )

        catalog = corpus / "catalog.csv"
        with open(catalog, "w", encoding="utf-8", newline="") as fh:
            writer = csv.DictWriter(fh, fieldnames=CATALOG_FIELDS)
            writer.writeheader()
            writer.writerows(rows)

        out_db = REPO_ROOT / "app" / "assets" / "demo" / "corpus_index.sqlite"
        out_db.parent.mkdir(parents=True, exist_ok=True)
        build_index(
            corpus,
            out_db,
            corpus_version="demo.1",
            built_at="2025-01-01T00:00:00Z",
        )
        print(f"Demo corpus written to {out_db}")


if __name__ == "__main__":
    main()
