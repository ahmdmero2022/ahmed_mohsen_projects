"""Create reference.docx (pandoc style template) in the EMH design language."""
import subprocess
from docx import Document
from docx.shared import Pt, RGBColor
subprocess.run(['pandoc', '-o', 'reference.docx', '--print-default-data-file', 'reference.docx'], check=True)
d = Document('reference.docx')
# royal blue and gold, as in apex/static/emh-theme.css
INK, GREEN = RGBColor(0x1C, 0x27, 0x33), RGBColor(0x24, 0x43, 0x9C)
DEEP, GOLD = RGBColor(0x17, 0x2A, 0x63), RGBColor(0x8C, 0x6A, 0x0B)
for st in d.styles:
    if st.type != 1: continue
    f = st.font
    if st.name in ('Normal', 'Body Text', 'First Paragraph', 'Compact'):
        f.name, f.size, f.color.rgb = 'IBM Plex Sans', Pt(10), INK
    if st.name.startswith('Heading') or st.name in ('Title', 'Subtitle'):
        f.name, f.color.rgb = 'IBM Plex Sans Condensed', DEEP if st.name == 'Title' else GREEN
        f.size = {'Title': Pt(28), 'Subtitle': Pt(13), 'Heading 1': Pt(18), 'Heading 2': Pt(14), 'Heading 3': Pt(12)}.get(st.name, f.size)
    if st.name in ('Source Code', 'Verbatim Char'):
        f.size = Pt(7.5)
    if st.name in ('Date', 'Author'):
        f.color.rgb, f.bold = GOLD, True

from docx.oxml import parse_xml
from docx.oxml.ns import nsdecls
# gold rule under the title and under level-1 headings
by_id = {st.style_id: st for st in d.styles}
by_id['Hyperlink'].font.color.rgb = GREEN  # a character style, so not in the loop above
for sid in ('Title', 'Heading1'):
    pPr = by_id[sid].element.get_or_add_pPr()
    for old in pPr.findall('{http://schemas.openxmlformats.org/wordprocessingml/2006/main}pBdr'):
        pPr.remove(old)
    pPr.append(parse_xml(f'<w:pBdr {nsdecls("w")}><w:bottom w:val="single" w:sz="12" w:space="4" w:color="C9A227"/></w:pBdr>'))
# tables: royal-deep header row with white bold text, light rules
tbl = by_id['Table'].element
for old in tbl.findall('{http://schemas.openxmlformats.org/wordprocessingml/2006/main}tblStylePr'):
    tbl.remove(old)
tbl.append(parse_xml(f"""<w:tblStylePr {nsdecls("w")} w:type="firstRow">
  <w:rPr><w:b/><w:color w:val="FFFFFF"/></w:rPr>
  <w:tcPr><w:shd w:val="clear" w:color="auto" w:fill="172A63"/></w:tcPr></w:tblStylePr>"""))
tblPr = tbl.find('{http://schemas.openxmlformats.org/wordprocessingml/2006/main}tblPr')
if tblPr is not None:
    for old in tblPr.findall('{http://schemas.openxmlformats.org/wordprocessingml/2006/main}tblBorders'):
        tblPr.remove(old)
    tblPr.append(parse_xml(f'<w:tblBorders {nsdecls("w")}><w:insideH w:val="single" w:sz="4" w:color="DBE1EC"/><w:bottom w:val="single" w:sz="4" w:color="DBE1EC"/></w:tblBorders>'))
d.save('reference.docx')
