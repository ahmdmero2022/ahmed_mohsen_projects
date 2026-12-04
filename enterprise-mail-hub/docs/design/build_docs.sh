#!/usr/bin/env bash
# Builds docs/design/EMH_Design_Document.{docx,html,pdf} from the Markdown + DDL appendix.
set -euo pipefail
cd "$(dirname "$0")"
ROOT=../..
FULL=_full.md
cp EMH_Design_Document.md "$FULL"
for f in 01_tables 02_indexes 04_triggers 05_views; do
  printf '\n## %s.sql\n\n```sql\n' "$f" >> "$FULL"
  cat "$ROOT/database/$f.sql" >> "$FULL"
  printf '\n```\n' >> "$FULL"
done
# Appendix C: the APEX build guide, with its own title replaced by the appendix heading
printf '\n# Appendix C — APEX build guide\n\nThis appendix is `apex/APEX_BUILD_GUIDE.md`, included as it stands.\n\n' >> "$FULL"
tail -n +2 "$ROOT/apex/APEX_BUILD_GUIDE.md" >> "$FULL"
python3 make_reference_docx.py
pandoc "$FULL" -o EMH_Design_Document.docx --reference-doc=reference.docx --toc --toc-depth=2 \
  --resource-path=. --highlight-style=tango
python3 docx_header_rows.py EMH_Design_Document.docx
pandoc "$FULL" -o EMH_Design_Document.html --standalone --toc --toc-depth=2 --css=doc.css \
  --embed-resources --resource-path=. --highlight-style=tango --metadata lang=en
node html_to_pdf.js EMH_Design_Document.html EMH_Design_Document.pdf
rm -f "$FULL"
ls -la EMH_Design_Document.*
