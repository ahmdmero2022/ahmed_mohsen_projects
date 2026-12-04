#!/usr/bin/env python3
"""Colours table header rows in the built Word file: royal-deep fill, white bold text.
The table style alone cannot do it, because the Compact paragraph style sets the text colour.
Usage: python3 docx_header_rows.py EMH_Design_Document.docx"""
import sys
from docx import Document
from docx.oxml import parse_xml
from docx.oxml.ns import nsdecls, qn

path = sys.argv[1]
d = Document(path)
rows = 0
for t in d.tables:
    tr = t.rows[0]._tr
    trPr = tr.find(qn('w:trPr'))
    if trPr is None or trPr.find(qn('w:tblHeader')) is None:
        continue
    rows += 1
    for tc in tr.iter(qn('w:tc')):
        tcPr = tc.get_or_add_tcPr()
        for old in tcPr.findall(qn('w:shd')): tcPr.remove(old)
        tcPr.append(parse_xml(f'<w:shd {nsdecls("w")} w:val="clear" w:color="auto" w:fill="172A63"/>'))
        for r in tc.iter(qn('w:r')):
            rPr = r.find(qn('w:rPr'))
            if rPr is None:
                rPr = parse_xml(f'<w:rPr {nsdecls("w")}/>'); r.insert(0, rPr)
            for tag in ('w:b', 'w:color'):
                for old in rPr.findall(qn(tag)): rPr.remove(old)
            rPr.append(parse_xml(f'<w:b {nsdecls("w")}/>'))
            rPr.append(parse_xml(f'<w:color {nsdecls("w")} w:val="FFFFFF"/>'))
d.save(path)
print(f'header rows coloured: {rows}')
