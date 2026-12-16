#!/usr/bin/env python3
"""Compare equal full-resolution frames inside the lens, in the margin and under the housing."""
import argparse, csv, json
from pathlib import Path
import numpy as np
from PIL import Image,ImageChops
from frame_compare import metrics

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("work",type=Path)
parser.add_argument("out",type=Path)
args = parser.parse_args()
args.out.mkdir(exist_ok=True,parents=True)

def sessions(label,res):
    rows={}
    path=args.work/f"lens-{label}-{res}.log"
    result=json.loads(path.with_suffix(".json").read_text())
    if result["status"] or result["errors"]:
        raise ValueError(f"{path}: failed lens check")
    for line in path.read_text().splitlines():
        if line.startswith("ASTER LENS {"):
            record=json.loads(line[len("ASTER LENS "):])
            rows[record["name"]]=record
    if len(rows)!=12:
        raise ValueError(f"{path}: incomplete sequence")
    return rows

def compare(a,b,region):
    diff=ImageChops.difference(a,b)
    delta=np.asarray(diff).max(axis=2)
    result=metrics(diff)
    for position,mask in region.items():
        samples=delta[mask]
        result[position+"_pixels"]=len(samples)
        result[position+"_max"]=int(samples.max())
        result[position+"_mae"]=float(samples.mean())
        result[position+"_gt2_pct"]=100*np.count_nonzero(samples>2)/len(samples)
    return result

records=[]
for res,w,h in [("hd",1920,1080),("uw",3440,1440)]:
    first,second=(sessions(label,res) for label in "AB")
    if first.keys()!=second.keys():
        raise ValueError("Missing frames")
    x=(np.abs(np.arange(w)+.5-w/2)/h-.17)**2
    y=((np.arange(h)+.5-h/2)/h)**2
    radius2=x[None,:]+y[:,None]
    inside=radius2<=.395**2
    outside=radius2>.46**2
    masks={"opening":inside,"margin":~(inside|outside),"housing":outside}
    for name,a in first.items():
        b=second[name]
        if any(a[k]!=b[k] for k in ("marks","overlay","fov")) or a["marks"]!=16 or b["clip"]!=b["overlay"]:
            raise ValueError(f"{res} {name}: load or visibility mismatch")
        with Image.open(args.work/"lens-A"/res/(name+".png")) as left, Image.open(args.work/"lens-B"/res/(name+".png")) as right:
            if left.size!=(w,h) or right.size!=left.size:
                raise ValueError("Unexpected capture size")
            delta=compare(left.convert("RGB"),right.convert("RGB"),masks)
        result=dict(res=res,name=name,marks=a["marks"],fov=a["fov"],overlay=a["overlay"],**delta)
        for k in ("frames","ms","p95"):
            result[k+"_a"]=a.get(k)
            result[k+"_b"]=b.get(k)
        records.append(result)
    print(res,"largest change inside",max(r["opening_max"] for r in records if r["res"]==res))
with (args.out/"eyepiece.csv").open("w",newline="",encoding="utf-8") as file:
    writer=csv.DictWriter(file,fieldnames=records[0],lineterminator="\n")
    writer.writeheader()
    for row in records:
        writer.writerow({k:round(v,8) if isinstance(v,float) else v for k,v in row.items()})
