"""Tách 16 nhãn dán từ artifact thiết kế "Tương tác Nhắn tin" ra SVG tĩnh.

Chạy một lần khi thiết kế đổi:
    python -I tool/chat_assets/extract_stickers.py <chat-tuong-tac.html>
Ghi tool/chat_assets/stickers/<id>.svg (nguồn, không đóng gói vào app). Ảnh
PNG trong assets/chat/stickers/ dựng từ các tệp này bằng render_stickers.py.

Ánh xạ: s-m1..8 → meo-01..08, s-x1..4 → xuong-01..04, s-c1..4 → chu-01..04.
`<use href="#k-…">` (thân mèo, mắt, miệng dùng chung) được chép thẳng vào
từng tệp để mỗi SVG đứng một mình.
"""
import pathlib
import re
import sys

src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
symbols = dict(re.findall(r'<symbol id="([sk]-[a-z0-9]+)" viewBox="0 0 120 120">(.*?)</symbol>', src))
parts = {k: v for k, v in symbols.items() if k.startswith("k-")}


def inline(body: str) -> str:
    return re.sub(r'<use href="#(k-[a-z]+)"/>', lambda m: "<g>" + parts[m.group(1)] + "</g>", body)


names = {f"s-m{i}": f"meo-{i:02d}" for i in range(1, 9)}
names.update({f"s-x{i}": f"xuong-{i:02d}" for i in range(1, 5)})
names.update({f"s-c{i}": f"chu-{i:02d}" for i in range(1, 5)})

out = pathlib.Path(__file__).with_name("stickers")
out.mkdir(exist_ok=True)
for sid, name in names.items():
    body = inline(symbols[sid])
    svg = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120" width="120" height="120">{body}</svg>\n'
    (out / f"{name}.svg").write_text(svg, encoding="utf-8")
    print(name)
