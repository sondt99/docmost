import sys, zipfile, hashlib, re
from xml.etree import ElementTree as ET
docx, probe = sys.argv[1], sys.argv[2]
W="{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
z=zipfile.ZipFile(docx); assert z.testzip() is None
root=ET.fromstring(z.read("word/document.xml"))
paras=["".join(t.text or "" for t in p.iter(W+"t")) for p in root.iter(W+"p")]
text="\n".join(paras)
media=[n for n in z.namelist() if n.startswith("word/media/") and not n.endswith("/")]
want=hashlib.sha256(open(probe,"rb").read()).hexdigest()
checks={
 "title is the first paragraph": paras[0]=="Báo cáo kiểm thử E2E",
 "heading text": "Phần mở đầu" in text,
 "Vietnamese paragraph intact": "Đoạn văn tiếng Việt có dấu, in đậm và mã lệnh." in text,
 "bullet items": "Mục một" in text and "Mục hai" in text,
 "code block": "echo MARKER_CODE_42" in text,
 "table (1) with its 4 cells": len(list(root.iter(W+"tbl")))==1 and all(c in text for c in ("Cột A","Cột B","ô 1","ô 2")),
 "exactly one embedded image": len(media)==1,
 "embedded image is byte-identical to the upload": len(media)==1 and hashlib.sha256(z.read(media[0])).hexdigest()==want,
 "external image not embedded or referenced": not any(b"example.com" in z.read(n) for n in z.namelist()),
 "bold run kept": any(r.find(W+"rPr") is not None and r.find(W+"rPr").find(W+"b") is not None and "".join(t.text or "" for t in r.iter(W+"t"))=="in đậm" for r in root.iter(W+"r")),
}
for k,v in checks.items(): print(("ok   " if v else "FAIL ")+k)
sys.exit(0 if all(checks.values()) else 1)
