"""Builds <dir>/contact.png: every NN_name.png in the directory on one labeled sheet (3 columns)."""
import glob
import os
import sys

from PIL import Image, ImageDraw

d = sys.argv[1]
files = sorted(f for f in glob.glob(os.path.join(d, "[0-9][0-9]_*.png")))
if not files:
    sys.exit("no tour images in " + d)
cols, tw = 3, 640
imgs = [Image.open(f).convert("RGB") for f in files]
th = int(tw * imgs[0].height / imgs[0].width)
rows = (len(imgs) + cols - 1) // cols
sheet = Image.new("RGB", (cols * tw, rows * th), (20, 20, 24))
draw = ImageDraw.Draw(sheet)
for i, (f, im) in enumerate(zip(files, imgs)):
    x, y = (i % cols) * tw, (i // cols) * th
    sheet.paste(im.resize((tw, th), Image.LANCZOS), (x, y))
    draw.rectangle([x, y, x + 210, y + 16], fill=(0, 0, 0))
    draw.text((x + 4, y + 2), os.path.basename(f)[:-4], fill=(255, 255, 255))
sheet.save(os.path.join(d, "contact.png"))
print("contact sheet:", os.path.join(d, "contact.png"))
