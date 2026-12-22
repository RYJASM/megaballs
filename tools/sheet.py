"""Contact sheet of screenshots: sheet.py out.jpg img img img..."""
import sys
from PIL import Image
out, files = sys.argv[1], sys.argv[2:]
cols = 2 if len(files) > 1 else 1
w, h = (960, 540) if cols == 2 else (1600, 900)
rows = -(-len(files) // cols)
o = Image.new("RGB", (w * cols, h * rows))
for i, f in enumerate(files):
    o.paste(Image.open(f).convert("RGB").resize((w, h), Image.LANCZOS), ((i % cols) * w, (i // cols) * h))
o.save(out, quality=88)
