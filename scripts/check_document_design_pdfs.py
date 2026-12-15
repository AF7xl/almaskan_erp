"""Validate synthetic PDFs produced by the actual Flutter export renderer."""
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

directory = Path(sys.argv[1])
ns = {"x": "http://www.w3.org/1999/xhtml"}
presets = ("classic", "modern", "minimal", "corporate", "traditional")
expected_totals = {"quote": "5,250.00", "invoice": "5,250.00", "tax": "1,575.00", "lpo": "105.00", "letterhead": "5,250.00", "receipt": "1,050.00", "statement": "550.00"}
for preset in presets:
    for kind, total in expected_totals.items():
        pdf = directory / f"{preset}-{kind}.pdf"
        assert pdf.is_file(), pdf
        text = subprocess.check_output(["pdftotext", "-layout", str(pdf), "-"], text=True)
        assert total in text, (pdf, "missing total")
        assert "Synthetic" in text, (pdf, "missing identity")
        if kind in ("quote", "invoice", "tax", "letterhead", "receipt"):
            assert "100000000000001" in text and "100000000000002" in text, (pdf, "missing TRN")
        if kind in ("quote", "invoice", "letterhead"):
            for i in range(1, 51):
                assert len(re.findall(rf"ITEM-{i:03d}\b", text)) == 1, (pdf, i, "missing or duplicated line")
        if kind == "tax":
            assert "Advance Amount" in text, pdf
        root = ET.fromstring(subprocess.check_output(["pdftotext", "-bbox-layout", str(pdf), "-"]))
        pages = root.findall(".//x:page", ns)
        assert pages, pdf
        if kind in ("quote", "invoice", "letterhead"):
            assert len(pages) > 1, (pdf, "multipage fixture expected")
        for page in pages:
            w, h = float(page.attrib["width"]), float(page.attrib["height"])
            assert abs(w - 595.28) < 1 and abs(h - 841.89) < 1, (pdf, "not A4")
            for word in page.findall(".//x:word", ns):
                x1, y1, x2, y2 = [float(word.attrib[k]) for k in ("xMin", "yMin", "xMax", "yMax")]
                assert -1 <= x1 <= x2 <= w + 1 and -1 <= y1 <= y2 <= h + 1, (pdf, "outside page", word.text)
        # Rasterize the first and final pages so the actual PDF output can be
        # inspected, not just a separate UI mockup.
        for number in sorted({1, len(pages)}):
            subprocess.run(["pdftoppm", "-f", str(number), "-l", str(number), "-r", "100", "-png",
                            str(pdf), str(directory / f"{preset}-{kind}-page{number}")], check=True)
        print(f"PDF_DESIGN_PASS {preset} {kind}: {len(pages)} pages")
