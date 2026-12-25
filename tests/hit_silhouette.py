#!/usr/bin/env python3
"""Compare A/B captures from hit_silhouette.gd. Requires NumPy and Pillow."""
import argparse, csv, json
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

SAMPLES = {
    "ground":("Потрошитель","walk","right","шаг, справа"),
    "shooter":("Игломёт","shooter_aim","left","прицеливание, слева"),
    "ram":("Таран","ram_charge","wall","разбег, со стены"),
    "catapult":("Катапульта","catapult_throw","right","бросок, справа"),
    "tank":("Бастион","walk","front","долина, спереди"),
    "super_tank":("Крушитель","strike","wall","удар, со стены"),
    "flyer":("Шершень","cruise","wall","полёт, со стены"),
    "kamikaze":("Смертник","dive","wall","пике, со стены"),
    "transporter":("Хватун","carry","front","перенос, спереди"),
    "reaper":("Жнец","phase1","wall","движение, со стены"),
    "burrower":("Землерой","phase1","wall","движение, со стены"),
    "starbreaker":("Звездобой","phase1","wall","движение, со стены"),
    "thunderwing":("Громокрыл","phase1","wall","движение, со стены"),
    "leviathan":("Левиафан","phase1","wall","движение, со стены"),
    "stormcaller":("Буревестник","phase1","wall","движение, со стены"),
    "scavenger":("Падальщик","phase1","wall","движение, со стены"),
}
ZONES = {
    "BODY":("#6a94ba","Тело"), "LEG":("#51ceaf","Ноги"), "TAIL":("#b692f6","Хвост"),
    "QUILL":("#cbdca2","Иглы"), "WING":("#69d2ef","Крылья"), "SAC":("#87b755","Мешок"),
    "GRIP":("#7496ff","Захваты"), "PASSENGER":("#cfc9e3","Пассажир")
}
ERRORS = {
    "miss":("#ff485c","Пропуск"), "false":("#ffa636","Контакт в пустоте"),
    "wrong":("#fff8d5","Другая часть или цель")
}
VIEWS = {"front","left","back","right","wall"}

class View:
    def __init__(self,path):
        with path.open("rb") as f:
            self.meta = m = json.loads(f.readline())
            n = m["size"]
            def read(dtype):
                return np.fromfile(f,dtype,n*n).reshape(n,n)
            self.ref, self.actual = read("u1"), read("u1")
            self.depth, self.distance, self.angle, self.surface = read("<f4"), read("<f4"), read("<f4"), read("u1")
            if f.read(1) or path.stem != f"{m['kind']}-{m['pose']}-{m['view']}" or n!=120:
                raise ValueError(f"{path}: invalid data")
        self.visible = self.ref!=0
        self.expected = np.asarray([0]+[p["id"] for p in m["parts"]])[self.ref]
        if not self.visible.any() or not np.array_equal(self.visible,np.isfinite(self.depth)):
            raise ValueError(f"{path}: invalid reference")

    def compare(self,other):
        if self.meta!=other.meta or not np.array_equal(self.ref,other.ref) or not np.array_equal(self.depth,other.depth):
            raise ValueError(f"{self.meta['kind']} {self.meta['pose']} {self.meta['view']}: A and B have different geometry")

    def masks(self):
        hit, vis = self.actual!=0, self.visible
        wrong = vis & hit & (self.actual!=self.expected)
        same = vis & hit & ~wrong
        return dict(miss=vis & ~hit,false=~vis & hit,wrong=wrong,
            wrong_actor=wrong & (self.actual//32 != self.expected//32),
            depth_over_2mm=same & (np.abs(self.depth-self.distance)>.002),
            normal_over_2deg=same & (self.angle>2),
            mesh_mismatch=same & (self.surface!=0) & (self.surface!=self.ref))

def border(ids):
    # Fixed one-pixel Chebyshev band on both sides. No samples discarded from the raw counts.
    padded = np.pad(ids,1)
    n = len(ids)
    return np.logical_or.reduce([ids!=padded[y:y+n,x:x+n] for y in range(3) for x in range(3)])

def gaps(vis):
    # Empty pixel with material on opposite sides in a row or column.
    result = np.zeros_like(vis)
    for axis in [0,1]:
        forward = np.logical_or.accumulate(vis,axis=axis)
        reverse = np.flip(np.logical_or.accumulate(np.flip(vis,axis),axis=axis),axis)
        result |= forward & reverse
    return result & ~vis

def counts(view):
    vis = view.visible
    edge, zone, gap = border(vis), border(view.expected), gaps(vis)
    errors = view.masks()
    c = Counter(rays=vis.size,visible=int(vis.sum()),empty=int((~vis).sum()),
        edge_visible=int((edge & vis).sum()),edge_empty=int((edge & ~vis).sum()),
        gap=int(gap.sum()),gap_false=int((gap & errors["false"]).sum()))
    for key,mask in errors.items():
        c[key] = int(mask.sum())
        if key in ERRORS:
            c[key+"_edge"] = int((edge & mask).sum())
    c["wrong_zone_boundary"] = int((errors["wrong"] & zone & ~edge).sum())
    c["mesh_reported"] = int((view.surface!=0).sum())
    return c

def ray(views,y,x,issue,edge):
    a = views["A"]
    m = a.meta
    i = a.ref[y,x]
    part = m["parts"][i-1] if i else dict(slot=-1,part="empty",id=0)
    origin = np.asarray(m["from"])+m["pitch"]*(x*np.asarray(m["x"])+y*np.asarray(m["y"]))
    direction = np.asarray(m["direction"])
    row = dict(kind=m["kind"],pose=m["pose"],view=m["view"],failure=issue,edge=int(edge[y,x]),
        slot=part["slot"],part=part["part"],expected_id=part["id"],x=x,y=y)
    for label,vec in [("origin",origin),("direction",direction)]:
        row.update({label+"_"+d:round(float(v),8) for d,v in zip("xyz",vec)})
    row["reference_m"] = round(float(a.depth[y,x]),6) if i else ""
    for side,view in views.items():
        surface = view.surface[y,x]
        row[side+"_id"] = view.actual[y,x]
        row[side+"_m"] = round(float(view.distance[y,x]),6) if view.actual[y,x] else ""
        row[side+"_surface"] = m["parts"][surface-1]["part"] if surface else ""
        row[side+"_normal_deg"] = round(float(view.angle[y,x]),5) if i and view.actual[y,x] else ""
    return row

def report_parts(views,parts,examples,residuals):
    a = views["A"]
    m = a.meta
    edge = border(a.visible)
    tests = {side:view.masks() for side,view in views.items()}
    if "B" in tests:
        masks = tests["B"]
        for y,x in np.argwhere(np.logical_or.reduce(list(masks.values()))):
            issue = " ".join(key for key,mask in masks.items() if mask[y,x])
            residuals.append(ray(views,y,x,issue,edge))
    for i,part in enumerate([dict(slot=-1,part="empty")]+m["parts"]):
        pixels = a.ref==i
        if i:
            row = parts[m["kind"],part["slot"],part["part"],part["zone"],part["id"]]
            row["visible"] += int(pixels.sum())
            row["edge"] += int((pixels & edge).sum())
            for side,errors in tests.items():
                for key in ["miss","wrong","mesh_mismatch"]:
                    row[side+"_"+key] += int((errors[key] & pixels).sum())
        for key in (["miss","wrong"] if i else ["false"]):
            select = tests["A"][key] & pixels
            index = (m["kind"],part["slot"],part["part"],key)
            if not select.any() or (index in examples and not examples[index]["edge"]):
                continue
            # Keep one reproducible ray per failure type and part, preferring non-edge samples.
            if (select & ~edge).any():
                select &= ~edge
            y,x = np.argwhere(select)[0]
            examples[index] = ray(views,y,x,key,edge)

def font(size,bold=False):
    for name in ("/System/Library/Fonts/Supplemental/Arial"+(" Bold" if bold else "")+".ttf",
            "DejaVuSans"+("-Bold" if bold else "")+".ttf"):
        try:
            return ImageFont.truetype(name,size)
        except OSError:
            pass
    raise FileNotFoundError("Install Arial or DejaVu Sans for the comparison sheet")

def rgb(color):
    return tuple(bytes.fromhex(color[1:]))

def tile(view,mark):
    palette = [rgb("#0e1721")]
    for part in view.meta["parts"]:
        zone = "PASSENGER" if part["slot"] else part["zone"]
        palette.append(rgb(ZONES[zone][0]))
    pixels = np.asarray(palette,np.uint8)[view.ref]
    if mark:
        for key,mask in view.masks().items():
            if key in ERRORS:
                pixels[mask] = rgb(ERRORS[key][0])
    return Image.fromarray(pixels).resize((240,240),Image.Resampling.NEAREST)

def sheet(path,samples):
    sheet = Image.new("RGB",(2352,2190),"#081019")
    draw = ImageDraw.Draw(sheet)
    title,heading,body,small = font(36,True),font(25,True),font(22),font(19)
    white,gray = "#eef3fa","#acbfd1"
    draw.text((36,21),"ФОРПОСТ АСТЕР     /     Прямые попадания",font=title,fill=white)
    draw.text((2315,34),"16 видов    /    Показан один из пяти ракурсов каждой выбранной позы    /    120 × 120 лучей",font=body,anchor="ra",fill=gray)
    x = 36
    for key,(color,label) in {**ZONES,**ERRORS}.items():
        if key=="miss":
            x += 64
        draw.rectangle((x,93,x+19,112),fill=color)
        draw.text((x+30,91),label,fill=white if key in ERRORS else gray,font=body)
        x += 76+draw.textlength(label,font=body)
    for i,(kind,(label,pose,view,caption)) in enumerate(SAMPLES.items()):
        x,y = 32+i%3*768,143+i//3*338
        draw.rounded_rectangle((x,y,x+750,y+318),radius=12,fill="#182634")
        draw.text((x+16,y+13),label,font=heading,fill=white)
        draw.text((x+734,y+15),caption,font=body,fill=gray,anchor="ra")
        for j,(key,cap) in enumerate([("A","Геометрия"),("A","A   /   до"),("B","B   /   после")]):
            left = x+9+j*246
            sheet.paste(tile(samples[kind][key],j>0),(left,y+51))
            draw.text((left+120,y+294),cap,font=small,fill=gray,anchor="ma")
    sheet.save(path)

def table(path,rows):
    with path.open("w",encoding="utf-8",newline="") as f:
        writer = csv.DictWriter(f,fieldnames=rows[0].keys(),lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)

def summarize(source,candidate,output):
    output.mkdir(parents=True,exist_ok=True)
    names = {path.name for path in source.glob("*.bin")}
    if len(names)!=260 or (candidate and names!={path.name for path in candidate.glob("*.bin")}):
        raise ValueError("Expected 260 matching views")
    poses,parts = defaultdict(set),defaultdict(Counter)
    details,groups,samples,examples,residuals = [],defaultdict(Counter),{},{},[]
    for name in sorted(names):
        a = View(source/name)
        m = a.meta
        kind = m["kind"]
        views = {"A":a}
        if candidate:
            views["B"] = View(candidate/name)
            a.compare(views["B"])
        poses[kind,m["pose"]].add(m["view"])
        if (m["pose"],m["view"])==SAMPLES[kind][1:3]:
            samples[kind] = views
        for side,view in views.items():
            c = counts(view)
            details.append(dict(kind=kind,pose=m["pose"],view=m["view"],pitch_mm=round(1000*m["pitch"],4),version=side,**c))
            groups[kind,side].update(c)
            groups["all",side].update(c)
        report_parts(views,parts,examples,residuals)
    if len(poses)!=52 or any(angles!=VIEWS for angles in poses.values()) or set(samples)!=set(SAMPLES):
        raise ValueError("Incomplete pose or view selection")
    summary = [dict(kind=kind,version=side,**groups[kind,side]) for kind in [*SAMPLES,"all"] for side in views]
    rows = [dict(kind=k,slot=s,part=p,zone=z,id=i,**data) for (k,s,p,z,i),data in sorted(parts.items())]
    table(output/"silhouette.csv",summary)
    table(output/"views.csv",details)
    table(output/"parts.csv",rows)
    if examples:
        table(output/"rays.csv",list(examples.values()))
    for row in summary:
        print(row["kind"],row["version"],*(row[k] for k in ["rays","visible",*ERRORS]))
    if candidate:
        if residuals:
            table(output/"residuals.csv",residuals)
        sheet(output/"silhouette.png",samples)
        b = groups["all","B"]
        if b["miss"]>b["miss_edge"] or b["false"]>b["false_edge"] or b["wrong"]>b["wrong_edge"]+b["wrong_zone_boundary"]:
            raise SystemExit("B: disagreements outside the one-pixel silhouette or zone boundaries, inspect views.csv")

if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source",type=Path)
    parser.add_argument("output",type=Path)
    parser.add_argument("--candidate",type=Path)
    args = parser.parse_args()
    summarize(args.source,args.candidate,args.output)
