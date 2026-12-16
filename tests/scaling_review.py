#!/usr/bin/env python3
"""Compare the fixed scale gallery against native SMAA, including two adjacent turns."""
import csv, sys
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw
from frame_compare import metrics

source, target = map(Path,sys.argv[1:])
native = source/"100-0"
samples = ["assault","pan-19","pan-20","zoom"]
modes = ["Native", "Bilinear", "FSR 1", "FSR 2.2", "MetalFX Spatial", "MetalFX Temporal"]
rows = []
sheets = target/"frames"
sheets.mkdir(exist_ok=True,parents=True)
for scale in [100,90,85,80,75,70]:
    folders=[native]+[source/f"{scale}-{i}" for i in [4,5,2,3] if (source/f"{scale}-{i}").is_dir()]
    if len(folders)==1:
        continue
    sheet=Image.new("RGB",(400*len(samples),226*len(folders)),"#101a23")
    for j,case in enumerate(folders):
        size,mode=map(int,case.name.split("-"))
        for i,name in enumerate(samples):
            path = name+".png"
            with Image.open(native/path) as ref, Image.open(case/path) as current:
                if ref.size!=(3440,1440) or ref.size!=current.size:
                    raise ValueError(f"{case}/{path} unexpected size")
                diff=ImageChops.difference(ref.convert("RGB"),current.convert("RGB"))
                data=metrics(diff)
                if j or scale==100:
                    rows.append(dict(scale=size,mode=mode,scaler=modes[mode],view=name,**data))
                x,y=400*i,226*j
                text=f"{name}   {modes[mode]} {size}%    MAE {data['mean_abs_8bit']:.2f}"
                ImageDraw.Draw(sheet).text((x+4,y+3),text,fill="white")
                left,top=(1520,610) if i==0 else (1520,520)
                sheet.paste(current.crop((left,top,left+398,top+202)),(x,y+21))
    sheet.save(sheets/f"scaling-{scale}.jpg",quality=94,subsampling=0)
with (target/"quality.csv").open("w",newline="",encoding="utf-8") as file:
    writer=csv.DictWriter(file,fieldnames=rows[0],lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
print(len(rows),"images")
