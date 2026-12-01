"""Dựng PNG nhãn dán (1x 120, 2x 240, 3x 360) từ tool/chat_assets/stickers/*.svg.

    python -I tool/chat_assets/render_stickers.py [đường-dẫn-chrome]

Vì sao PNG mà không vẽ SVG lúc chạy: nhãn có chữ (font Be Vietnam Pro) và
nét viền dày; ảnh dựng sẵn thì giống hệt thiết kế trên mọi máy, không thêm
thư viện SVG vào app, không tốn công phân tích SVG mỗi lần cuộn bảng.
Dùng Chrome không giao diện (nền trong suốt) + font của chính app.
"""
import os
import pathlib
import subprocess
import sys
import tempfile

root = pathlib.Path(__file__).resolve().parents[2]
src = pathlib.Path(__file__).with_name("stickers")
dest = root / "assets" / "chat" / "stickers"
chrome = sys.argv[1] if len(sys.argv) > 1 else r"C:\Program Files\Google\Chrome\Application\chrome.exe"
fonts = (root / "assets" / "fonts").as_uri()

faces = "".join(
    f"@font-face{{font-family:'Be Vietnam Pro';src:url('{fonts}/BeVietnamPro-{n}.ttf');font-weight:{w}}}"
    for n, w in [("Regular", 400), ("Medium", 500), ("SemiBold", 600), ("Bold", 700), ("ExtraBold", 800)]
)

with tempfile.TemporaryDirectory() as tmp:
    for svg in sorted(src.glob("*.svg")):
        html = pathlib.Path(tmp) / f"{svg.stem}.html"
        html.write_text(
            f"<!doctype html><meta charset=utf-8><style>{faces}html,body{{margin:0;background:transparent}}"
            f"svg{{display:block;width:120px;height:120px}}</style>{svg.read_text(encoding='utf-8')}"
            "<script>document.fonts.ready.then(()=>document.title='ok')</script>",
            encoding="utf-8",
        )
        for scale, sub in [(1, ""), (2, "2.0x"), (3, "3.0x")]:
            out = dest / sub / f"{svg.stem}.png" if sub else dest / f"{svg.stem}.png"
            out.parent.mkdir(parents=True, exist_ok=True)
            subprocess.run(
                [chrome, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                 "--default-background-color=00000000", f"--force-device-scale-factor={scale}",
                 "--window-size=120,120", "--virtual-time-budget=2000",
                 f"--screenshot={out}", html.as_uri()],
                check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
        print(svg.stem)
