"""Build the mode thumbnails and the app icon from clean in-game renders.
make_art.py <folder with t_*.png>   (made with: round --clean=1 ... --name=t_... and round --icon=1 --clean=1 --name=t_)"""
import sys, os
from PIL import Image, ImageDraw, ImageFilter
src = sys.argv[1]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# name: (file, vertical centre of the crop)
picks = {"race": ("t_race_live_15", 0.60), "knockout": ("t_ko_live_06", 0.52), "deathmatch": ("t_dm_live_05", 0.60),
         "plinko": ("t_pl_live_07", 0.45), "coins": ("t_co_live_12", 0.55)}
os.makedirs(f"{root}/assets/ui", exist_ok=True)
for name, (f, cy) in picks.items():
    im = Image.open(f"{src}/{f}.png").convert("RGB")
    w, h = im.size
    ch = int(w * 0.5)
    y = max(0, min(h - ch, int(h * cy - ch / 2)))
    im.crop((0, y, w, y + ch)).resize((960, 480), Image.LANCZOS).save(f"{root}/assets/ui/mode_{name}.jpg", quality=90)

N = 1024
shot = Image.open(f"{src}/t_icon.png").convert("RGB")
W = shot.size[1]
cx, cyy, r = shot.size[0] // 2, W // 2 - int(W * 0.007), int(W * 0.5 * 0.612)
ball = shot.crop((cx - r, cyy - r, cx + r, cyy + r)).resize((720, 720), Image.LANCZOS)
SS = 4
mask = Image.new("L", (720 * SS, 720 * SS), 0)
ImageDraw.Draw(mask).ellipse((5 * SS, 5 * SS, 715 * SS, 715 * SS), fill=255)
mask = mask.resize((720, 720), Image.LANCZOS)
tile = Image.new("L", (N * 2, N * 2), 0)
ImageDraw.Draw(tile).rounded_rectangle((64, 64, N * 2 - 64, N * 2 - 64), 360, fill=255)
tile = tile.resize((N, N), Image.LANCZOS)
bg = Image.new("RGB", (N, N))
d = ImageDraw.Draw(bg)
for y in range(N):
    t = y / N
    d.line((0, y, N, y), fill=(int(255 - 22 * t), int(188 - 48 * t), int(48 - 30 * t)))
shade = Image.new("L", (N, N), 0)
ImageDraw.Draw(shade).ellipse((190, 770, 834, 910), fill=150)
bg.paste((70, 26, 6), (0, 0), shade.filter(ImageFilter.GaussianBlur(34)))
bg.paste(ball, (152, 140), mask)
icon = Image.new("RGBA", (N, N), (0, 0, 0, 0))
icon.paste(bg, (0, 0), tile)
icon.resize((256, 256), Image.LANCZOS).save(f"{root}/assets/icon.png")
icon.save(f"{root}/assets/icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
icon.save(f"{src}/icon_big.png")
