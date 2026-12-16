#!/usr/bin/env python3
"""Compare matching Godot PNGs in decoded 8-bit RGB. Ignore alpha and never rescale the inputs for metrics."""
import argparse, csv, math
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw

FORMATS = {(1920,1080):"HD", (3440,1440):"UW"}
VIEWS = ("front","lamps","court","bridge","glass","valley","zoom")
GALLERY = {f"{phase}-{view}.png" for phase in ("light","dark","storm") for view in VIEWS}
GALLERY.update(f"kind-{i}.png" for i in range(9))
ROWS = 5
WIDTH = 520

def frames(folder, gallery):
    if not folder.is_dir():
        raise ValueError(f"Missing directory: {folder}")
    paths = {p.relative_to(folder) for p in folder.rglob("*.png") if p.is_file()}
    if gallery:
        paths = {p for p in paths if p.name in GALLERY}
    if not paths:
        raise ValueError(f"No matching captures in {folder}")
    return paths

def metrics(diff):
    # A pixel crosses a threshold if any of its three channels does.
    rgb = np.asarray(diff)
    peak = rgb.max(axis=2)
    histogram = np.bincount(rgb.ravel(),minlength=256)
    levels = np.arange(256,dtype=np.int64)
    mae = int(histogram @ levels) / rgb.size
    mse = int(histogram @ (levels * levels)) / rgb.size
    return dict(mean_abs_8bit=mae,percent_pixels_gt8=100*np.count_nonzero(peak>8)/peak.size,
        percent_pixels_gt32=100*np.count_nonzero(peak>32)/peak.size,max_channel_delta=int(peak.max()),
        changed_pixels=int(np.count_nonzero(peak)),pixels=peak.size,
        psnr_db=10*math.log10(255**2/mse) if mse else math.inf)

def contact(sheet, index, row, a, b, diff, gain):
    height = round(WIDTH*a.height/a.width)
    if index%ROWS == 0:
        sheet = Image.new("RGB",(3*(WIDTH+12)+12,40+ROWS*(height+36)),"#111923")
        draw = ImageDraw.Draw(sheet)
        for column,title in enumerate(["A","B",f"Absolute RGB difference x{gain}"]):
            draw.text((12+column*(WIDTH+12),10),title,fill="#92d7ed")
    top = 36+(index%ROWS)*(height+36)
    label = f"{row['format']}  {row['name']}    MAE {row['mean_abs_8bit']:.6g}    changed {row['changed_pixels']} px    max {row['max_channel_delta']}"
    ImageDraw.Draw(sheet).text((12,top),label,fill="white")
    for column,frame in enumerate([a,b,diff.point(lambda channel:min(255,channel*gain))]):
        tile = frame.resize((WIDTH,height),Image.Resampling.LANCZOS)
        sheet.paste(tile,(12+column*(WIDTH+12),top+22))
    return sheet

def compare(args):
    groups = {}
    for left,right in args.pair:
        if left.resolve() == right.resolve():
            raise ValueError(f"A and B are the same directory: {left}")
        for folder in (left,right):
            if args.sheets and args.sheets.resolve().is_relative_to(folder.resolve()):
                raise ValueError("Keep the sheets outside the capture directories")
        a,b = frames(left,args.gallery),frames(right,args.gallery)
        if a != b:
            raise ValueError(f"Unpaired PNGs: {sorted(map(str,a^b))}")
        for name in sorted(a):
            with Image.open(left/name) as first, Image.open(right/name) as second:
                if first.size != second.size:
                    raise ValueError(f"{name}: mismatched sizes {first.size} and {second.size}")
                size = first.size
            key = name.name if args.gallery else str(name)
            group = groups.setdefault(size,{})
            if key in group:
                raise ValueError(f"Duplicate capture: {size} {key}")
            group[key] = (left/name,right/name)
    if args.gallery:
        if set(groups) != set(FORMATS):
            raise ValueError(f"Expected HD and UW gallery, got {list(groups)}")
        for size,group in groups.items():
            missing = GALLERY - group.keys()
            if missing:
                raise ValueError(f"{size} missing {sorted(missing)}")
    if args.sheets:
        args.sheets.mkdir(parents=True,exist_ok=True)
    records = []
    for size,group in sorted(groups.items()):
        label = FORMATS.get(size,f"{size[0]}x{size[1]}")
        rows = []
        sheet = None
        for index,(name,(left,right)) in enumerate(sorted(group.items())):
            with Image.open(left) as first, Image.open(right) as second:
                a,b = first.convert("RGB"),second.convert("RGB")
            diff = ImageChops.difference(a,b)
            row = dict(format=label,name=name,**metrics(diff),width=size[0],height=size[1])
            rows.append(row)
            if args.sheets:
                sheet = contact(sheet,index,row,a,b,diff,args.gain)
                if (index+1)%ROWS == 0 or index+1 == len(group):
                    sheet.save(args.sheets/f"{label}-{index//ROWS+1:02d}.png")
        print(label,len(rows),"pairs, identical",sum(row["changed_pixels"]==0 for row in rows))
        for field in ("mean_abs_8bit","percent_pixels_gt8","percent_pixels_gt32","max_channel_delta","changed_pixels","psnr_db"):
            worst = (min if field=="psnr_db" else max)(rows,key=lambda r:r[field])
            print(field,worst[field],worst["name"])
        records.extend(rows)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    with args.output.open("w",newline="",encoding="utf-8") as output:
        writer = csv.DictWriter(output,fieldnames=records[0],lineterminator="\n")
        writer.writeheader()
        writer.writerows(records)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output",type=Path,help="Per-frame CSV file")
    parser.add_argument("--pair",type=Path,nargs=2,metavar=("A","B"),action="append",required=True,
        help="Capture directories with matching relative paths. Repeat for additional resolutions")
    parser.add_argument("--gallery",action="store_true",help="Require both 30-frame --capture-set galleries and skip incidental captures")
    parser.add_argument("--sheets",type=Path,help="Optional directory for five-row A/B/difference sheets")
    parser.add_argument("--gain",type=int,default=16,help="Display multiplier for absolute differences, before downsampling")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".csv" or args.gain < 1:
        parser.error("Use a .csv output path and a positive gain")
    try:
        compare(args)
    except (OSError,ValueError) as error:
        parser.error(str(error))
