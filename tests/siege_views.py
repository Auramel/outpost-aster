#!/usr/bin/env python3
"""Build a local A/B viewer for the 3440×1440 siege captures. Copy the original PNGs unchanged."""
import argparse, json, math, shutil, struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TIMES = (165,170,175,180,185,190,195,200,210,220,240)
SIZE = (3440,1440)
SEED = 723

def frames(work,side):
    path = work/f"view{side}-{SEED}.log"
    samples, cameras = {}, {}
    setup = None
    for line in path.read_text(encoding="utf-8",errors="replace").splitlines():
        if line.startswith("SIEGE setup "):
            setup = json.loads(line.split(" ",2)[2])
        if line.startswith("SIEGE sample "):
            sample = json.loads(line.split(" ",2)[2])
            samples[sample["t"]] = sample
        if line.startswith("SIEGE camera "):
            camera = json.loads(line.split(" ",2)[2])
            if camera["second"] in cameras:
                raise ValueError(f"{path}: duplicate frame at {camera['second']} s")
            cameras[camera["second"]] = camera
    if not setup or setup["seed"]!=SEED or setup["hz"]!=60 or setup["garrison"] or setup["mounts"] not in ([2,0,1,0],[6,0,1,0]):
        raise ValueError(f"{path}: wrong setup")
    result = {}
    for second in TIMES:
        image = work/f"frames-view{side}"/f"{SEED}-{second}.png"
        sample = samples.get(second*setup["hz"])
        camera = cameras.get(second)
        if not sample or not camera:
            raise ValueError(f"{path}: missing camera or sample at {second} s")
        with image.open("rb") as f:
            if f.read(16)!=b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" or struct.unpack(">II",f.read(8))!=SIZE:
                raise ValueError(f"{image}: expected 3440x1440 PNG")
        points = camera["points"]
        for x,y,wx,wz in points:
            if not (0<=x<=SIZE[0] and 0<=y<=SIZE[1] and math.isfinite(wx) and math.isfinite(wz)):
                raise ValueError(f"{image}: invalid camera projection")
        xs = [p[2] for p in points]
        group = max((sum(x<=p<=x+20 for p in xs) for x in xs),default=0)
        if len(points)!=sample["visible"] or sample["group"]!=group:
            raise ValueError(f"{image}: camera markers disagree with the sample")
        result[second] = dict(src=f"views/{side}/{image.name}",points=points,
            **{k:sample[k] for k in ("visible","group","dark","storm")})
    angles = {(camera["eye"],camera["forward"],setup["fov"]) for camera in cameras.values()}
    return result,angles,setup["mounts"]

def build(work,out):
    a,view_a,mounts_a = frames(work,"A")
    b,view_b,mounts_b = frames(work,"B")
    if mounts_a != mounts_b:
        raise ValueError("Starting defenses changed between captures")
    if len(view_a)!=1 or view_a!=view_b:
        raise ValueError("Camera position, direction or FOV changed between captures")
    data = [dict(second=t,A=a[t],B=b[t]) for t in TIMES]
    for side,items in [("A",a),("B",b)]:
        for frame in items.values():
            dest = out/frame["src"]
            dest.parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(work/f"frames-view{side}"/dest.name,dest)
    path = out/"views.html"
    path.write_text(PAGE.replace("@DATA@",json.dumps(data,allow_nan=False,separators=(",",":"))),encoding="utf-8")
    print(f"{path}  {len(data)} pairs")

PAGE = """<!doctype html>
<html lang="ru">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Форпост Астер · Осада со стены</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#0b1118;color:#eef3f8;font:16px/1.45 system-ui,sans-serif;font-variant-numeric:tabular-nums}
main{max-width:2300px;margin:auto;padding:clamp(12px,2.4vw,48px)}
header,.toolbar,.sizes,.info,.legend,.caption{display:flex;align-items:center;gap:12px;flex-wrap:wrap}
header,.info,.caption,.toolbar,.legend{justify-content:space-between}
header{margin-bottom:20px}
h1,h2,p{margin:0}
h1{font-size:clamp(23px,2vw,34px);line-height:1.2;letter-spacing:-.03em}
h2{font-size:18px}
p,.hint,.caption,.legend{font-size:14px;color:#b2c2d2}
.legend{margin-bottom:8px}
a{color:#88dcf6;text-underline-offset:3px}
button,input,label{cursor:pointer}
button{color:inherit;font:inherit;border:1px solid #334456;border-radius:6px;padding:7px 12px;background:#182330}
button:hover{background:#263a4d}
button[aria-pressed=true]{border-color:#9bdff9;background:#213b50}
button:focus-visible,input:focus-visible,a:focus-visible,.window:focus-visible{outline:2px solid #fff;outline-offset:3px}
#times{display:grid;grid-template-columns:30px repeat(11,minmax(0,1fr));gap:5px}
#times>*{display:grid;grid-template-rows:repeat(3,24px);text-align:center;align-items:center;padding:5px 0}
#times span{font-size:14px;color:#99aec1}
#times .group,.legend b{color:#ffcb68;font-weight:700}
.toolbar{margin:18px 0}
label{display:flex;align-items:center;gap:9px}
input{width:18px;height:18px;margin:0;accent-color:#8ae6ce}
.sizes{gap:6px}
.sizes button{font-size:14px}
#pair{display:grid;grid-template-columns:1fr 1fr;gap:16px}
article{min-width:0;background:#131e2a;border:1px solid #2b3d4f;border-radius:10px;overflow:hidden}
.info,.caption{padding:10px 14px;gap:6px}
.info b{color:#8ae6ce}
.window{width:100%;aspect-ratio:43/18;position:relative;overflow:hidden;cursor:zoom-in;user-select:none;background:black}
.window:focus-visible{outline-offset:-3px}
.zoom .window{touch-action:none;cursor:grab}
.zoom .window:active{cursor:grabbing}
.plane{position:absolute;top:0;left:0;transform-origin:top left;pointer-events:none}
img{display:block;width:100%;height:100%}
.mark{position:absolute;pointer-events:auto;transform:translate(-50%,-50%);width:15px;height:15px;border:2px solid #ffdc72;
    border-radius:50%;box-shadow:0 0 0 1px #1c130a,0 0 5px #000,inset 0 0 2px #000}
.zoom .mark{width:24px;height:24px}
.clean .mark{display:none}
footer{margin-top:16px;max-width:115ch}
footer p+p{margin-top:7px}
@media(max-width:980px){#pair{grid-template-columns:1fr}}
@media(max-width:620px){
    #times{grid-template-columns:16px repeat(11,minmax(0,1fr));gap:2px}
    #times button,#times span{font-size:12px}
    .toolbar{gap:10px}
    .info,.caption{padding:8px 10px;font-size:14px}
    .sizes button{padding:6px 9px}
    .legend{gap:4px}
}
</style>
<main>
<header><h1>Осада со стены</h1><p>Красный каньон R5 · Стартовая оборона · Seed 723 · 3440 × 1440</p></header>
<div class="legend"><span>Максимум видимых наземных целей на 20 м фронта</span><b>Группа от 3 целей</b></div>
<nav id="times" aria-label="Время матча в секундах"><div><span>с</span><b>A</b><b>B</b></div></nav>
<div class="toolbar">
<strong id="moment" aria-live="polite"></strong>
<label><input id="marks" type="checkbox" checked>Отметить видимые цели</label>
<div class="sizes" role="group" aria-label="Масштаб обеих картинок">
<button data-size="0">Весь кадр</button><button data-size="1">100 %</button><button data-size="2">200 %</button>
</div>
</div>
<div id="pair"></div>
<template id="panel">
<article>
<div class="info"><h2></h2><span></span></div>
<div class="window" tabindex="0"><div class="plane"><img draggable="false"></div></div>
<div class="caption"><span></span><a target="_blank" rel="noopener">Открыть исходный PNG ↗</a></div>
</article>
</template>
<footer>
<p>Клик увеличивает выбранную точку. Перетаскивание сдвигает оба кадра. ← → меняют время, Shift и стрелки сдвигают область.</p>
<p>Время указано по тактам физики, 60 Гц. Кольца отмечают проекции центров наземных целей в полосе от 25 до 77 м по Z и от −55 до 55 м по X.
Проверены поле зрения, дальность с учётом тумана и отсутствие твёрдого препятствия до центра.
Различимость в темноте и перекрытие другими жуками не оцениваются.</p>
</footer>
</main>
<script>
const frames = @DATA@
const pair = document.querySelector('#pair'), times = document.querySelector('#times')
const marks = document.querySelector('#marks'), sizes = document.querySelectorAll('[data-size]')
const W = 3440, H = 1440
let index = 0, zoom = 0, x = W/2, y = H/2, drag
const buttons = frames.map((f,i)=>{
    const button = document.createElement('button')
    button.innerHTML = '<strong>'+f.second+'</strong>'+['A','B'].map(k=>
        '<span class="'+(f[k].group>=3?'group':'')+'">'+f[k].group+'</span>').join('')
    button.setAttribute('aria-label',f.second+' с, A '+f.A.group+', B '+f.B.group)
    button.onclick = ()=>show(i)
    times.append(button)
    return button
})
const panels = ['A','B'].map(side=>{
    const node = document.querySelector('#panel').content.firstElementChild.cloneNode(true)
    const area = node.querySelector('.window'), plane = node.querySelector('.plane')
    node.querySelector('h2').textContent = side==='A'?'A · До':'B · После'
    area.setAttribute('aria-label','Кадр '+side)
    area.onpointerdown = e=>{
        if(e.button!==0 || !e.isPrimary) return
        area.setPointerCapture(e.pointerId)
        drag = {id:e.pointerId,x,y,u:e.clientX,v:e.clientY,moved:false}
    }
    area.onpointermove = e=>{
        if(!drag || drag.id!==e.pointerId) return
        const dx = e.clientX-drag.u, dy = e.clientY-drag.v
        if(Math.hypot(dx,dy)>4) drag.moved = true
        if(!drag.moved || !zoom) return
        x = drag.x-dx/zoom
        y = drag.y-dy/zoom
        place()
    }
    area.onpointerup = e=>{
        if(!drag || drag.id!==e.pointerId) return
        if(!drag.moved){
            const r = plane.getBoundingClientRect()
            x = W*(e.clientX-r.left)/r.width
            y = H*(e.clientY-r.top)/r.height
            scale(zoom?0:1)
        }
        drag = null
    }
    area.onpointercancel = ()=>{drag=null}
    pair.append(node)
    return {node,area,plane,side}
})
function place(){
    const rect = panels[0].area.getBoundingClientRect()
    const s = zoom || rect.width/W
    const halfW = Math.min(W/2,rect.width/(2*s)), halfH = Math.min(H/2,rect.height/(2*s))
    x = Math.max(halfW,Math.min(W-halfW,x))
    y = Math.max(halfH,Math.min(H-halfH,y))
    const dx = Math.round(rect.width/2-x*s), dy = Math.round(rect.height/2-y*s)
    for(const {plane} of panels){
        plane.style.width = W*s+'px'
        plane.style.height = H*s+'px'
        plane.style.transform = 'translate('+dx+'px,'+dy+'px)'
    }
}
function scale(value){
    zoom = value
    pair.classList.toggle('zoom',!!zoom)
    sizes.forEach(b=>b.setAttribute('aria-pressed',+b.dataset.size===zoom))
    place()
}
function show(i){
    index = (i+frames.length)%frames.length
    const frame = frames[index]
    document.querySelector('#moment').textContent = frame.second+' с · '+(index+1)+' из '+frames.length
    buttons.forEach((b,j)=>b.setAttribute('aria-pressed',j===index))
    for(const {node,plane,side} of panels){
        const f = frame[side]
        node.querySelector('.info span').innerHTML = 'Видно <b>'+f.visible+'</b> · Макс. на 20 м <b>'+f.group+'</b>'
        node.querySelector('.caption span').textContent = (f.dark?'Тёмная ночь':'Светлая ночь')+(f.storm?' · Буря':' · Без бури')
        node.querySelector('a').href = f.src
        const img = plane.querySelector('img')
        img.alt = 'Осада, '+side+', '+frame.second+' с'
        img.src = f.src
        plane.replaceChildren(img)
        for(const [u,v,wx,wz] of f.points){
            const mark = document.createElement('i')
            mark.className = 'mark'
            mark.title = 'X = '+wx.toFixed(2)+' м · Z = '+wz.toFixed(2)+' м'
            mark.style.left = 100*u/W+'%'
            mark.style.top = 100*v/H+'%'
            plane.append(mark)
        }
    }
    place()
}
marks.onchange = ()=>pair.classList.toggle('clean',!marks.checked)
sizes.forEach(b=>b.onclick=()=>scale(+b.dataset.size))
window.onresize = place
window.onkeydown = e=>{
    if(e.metaKey || e.ctrlKey || e.altKey || !e.key.startsWith('Arrow')) return
    if(e.shiftKey && zoom){
        x += ((e.key==='ArrowRight')-(e.key==='ArrowLeft'))*100/zoom
        y += ((e.key==='ArrowDown')-(e.key==='ArrowUp'))*100/zoom
        place()
    }else if(!e.shiftKey && ['ArrowLeft','ArrowRight'].includes(e.key)){
        show(index+(e.key==='ArrowLeft'?-1:1))
        if(times.contains(document.activeElement)) buttons[index].focus()
    }else return
    e.preventDefault()
}
scale(0)
show(0)
marks.onchange()
</script>
</html>
"""

if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work",type=Path,nargs="?",default=ROOT/".tools/tmp/contact-siege/siege")
    parser.add_argument("out",type=Path,nargs="?",default=ROOT/"docs/siege_02")
    args = parser.parse_args()
    build(args.work,args.out)
