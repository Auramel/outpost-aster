"""Write a standalone XZ comparison of two stage8_front field replays.

python3 tests/stage8_front_view.py --before BASE --after FINAL --out фронт.html
BASE and FINAL can be run folders, field-mixed-71 folders or field.json files.
"""
import argparse
import json
from pathlib import Path


# Same reference banks as scripts/swarm_frontage.gd and tests/swarm_front.py.
# Only the four measured sections carry counts.
BANKS = [[32, -28, 34], [60, -45, 53], [100, -57, 65], [150, -68, 76],
         [200, -81, 89], [300, -94, 102], [400, -96, 104], [500, -92, 100], [600, -83, 90]]
GATES = [400, 200, 100, 60]


def replay(path):
    if path.is_dir():
        if not (path / "field.json").is_file():
            path /= "field-mixed-71"
        path /= "field.json"
    data = json.loads(path.read_text(encoding="utf-8"))
    meta, actors = data["meta"], data["releases"]
    if (not data["finished"] or data["errors"] or data["lost"] or meta["mode"] != "mixed"
            or data["steps"] != 12300 or meta["sample"] != 2 or meta["gates_z"][:4] != GATES
            or len(actors) != meta["wave_size"]):
        raise ValueError(f"Incomplete or incompatible replay: {path}")

    # The last survey at 205 s follows the regular 2…204 s sequence.
    frames = {s["step"]: [[], []] for s in data["samples"]}
    if len(data["samples"]) != len(frames) or list(frames) != [*range(120, 12300, 120), 12300]:
        raise ValueError(f"Missing survey in {path}")
    sources = [set(), set()]
    schedule = []
    for actor in actors:
        schedule.append(tuple(actor[k] for k in ("step", "time", "origin", "kind", "air")))
        if actor["carried"] or actor["kind"] == "RAM":
            continue
        group = int(actor["air"])
        x, _, z = actor["origin"]
        sources[group].add((round(x, 2), round(z, 2)))
        for tick, x_cm, z_cm, _ in actor.get("trail", []):
            if tick not in frames or type(x_cm) is not int or type(z_cm) is not int:
                raise ValueError(f"Invalid trail in {path}")
            frames[tick][group].extend((x_cm, z_cm))
    if not all(any(frame[g] for frame in frames.values()) for g in (0, 1)):
        raise ValueError(f"Missing ground or air trails in {path}")
    return meta, schedule, [sorted(s) for s in sources], list(frames.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, required=True)
    parser.add_argument("--after", type=Path, required=True)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    meta, launches, sources, before = replay(args.before)
    other, releases, exits, after = replay(args.after)
    if launches != releases or exits != sources or any(
            meta[k] != other[k] for k in ("key", "start", "gates_z", "defense", "seconds")):
        raise ValueError("Replays differ in starting conditions, release schedule or reference sections")

    frames = list(zip(before, after))
    # One common instant. Count air units within the 24 m strip in both runs.
    def air_at_400(pair):
        return sum(abs(z - 40000) < 1200 for frame in pair for z in frame[1][1::2])

    peak = max(range(len(frames)), key=lambda i: air_at_400(frames[i]))
    if not air_at_400(frames[peak]):
        raise ValueError("No air units around Z400")
    data = dict(frames=frames, peak=peak, sources=sources, banks=BANKS, gates=GATES,
                gate=meta["gates_z"][-1], start=meta["start"], key=meta["key"], size=len(launches))
    payload = json.dumps(data, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")
    out = args.out or (args.after if args.after.is_dir() else args.after.parent) / "фронт.html"
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("x", encoding="utf-8") as stream:
        stream.write(PAGE.replace("__REPLAY__", payload))
    print(out, "frames", len(frames), "peak_s", min(205, 2 * (peak + 1)))


PAGE = r"""<!doctype html>
<html lang="ru"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Ширина фронта · Форпост Астер</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#111214;color:#f1f1f1;font:14px/1.45 system-ui,sans-serif;font-variant-numeric:tabular-nums}
main{max-width:1080px;margin:auto;padding:20px 24px}
header,.bar,.title,.legend,nav{display:flex;align-items:center;gap:12px}
header,.title{justify-content:space-between}
small,.meta{color:#bebfc1}small{font-size:12px;letter-spacing:.13em;text-transform:uppercase}
h1,h2,p{margin:0}h1{font-size:clamp(23px,3vw,32px);letter-spacing:-.03em}h2{font-size:19px}
nav{gap:4px;padding:4px;border:1px solid #3a3b3d;border-radius:8px}
button{color:#e5e6e8;border:1px solid #505255;border-radius:5px;background:#222324;padding:7px 12px;cursor:pointer;font:inherit}
button:hover{background:#393b3e}button:focus-visible,input:focus-visible{outline:2px solid #81d8e7;outline-offset:2px}
nav button{background:transparent;border-color:transparent}nav [aria-pressed=true]{background:#e8e9ea;color:#161719;font-weight:650}
.bar{margin:15px 0 12px}#play{min-width:106px}#time{min-width:59px;font-size:17px;font-weight:650}
input{flex:1;min-width:90px;accent-color:#89d7a2;cursor:pointer}#peak{border-color:#557c64;color:#9be2ae}
.pair{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:14px}
article{border:1px solid #3a3b3d;border-radius:9px;overflow:hidden;background:#17191b}
.title{padding:9px 16px;border-bottom:1px solid #35373a;background:#202224}
canvas{display:block;width:100%;height:clamp(495px,calc(100vh - 298px),830px);cursor:crosshair}
.legend{flex-wrap:wrap;margin:11px 0 5px;gap:6px 19px}.land{color:#ffc375}.air{color:#75e8fa}
#cursor{margin-left:auto;color:#e3e5e6}footer{color:#adb1b5;font-size:13px}
@media(max-width:720px){
 main{padding:12px}header,.bar{flex-wrap:wrap;gap:7px}nav{width:100%}nav button{flex:1}
 .pair{gap:6px}.title{padding:6px;flex-wrap:wrap;gap:2px 6px}.title span{font-size:12px}
 #clock{display:none}button{padding:7px}#play{min-width:87px}canvas{height:495px}
}
</style>
<main>
<header>
 <div><small>Форпост Астер · Красный каньон</small><h1>Ширина фронта</h1>
 <p class="meta" id="run"></p></div>
 <nav aria-label="Группа целей">
 <button data-group="0">Земля</button><button data-group="1" aria-pressed="true">Воздух</button>
 <button data-group="2">Вместе</button></nav>
</header>
<div class="bar">
 <button id="play">▶ Пуск</button><output id="time" for="slider"></output>
 <input id="slider" type="range" min="0" step="1" aria-label="Время записи">
 <span id="clock" class="meta"></span><button id="peak">Пик у Z 400</button>
</div>
<div class="pair">
 <article><div class="title"><h2>До</h2><span></span></div><canvas aria-label="Фронт до изменений"></canvas></article>
 <article><div class="title"><h2>После</h2><span></span></div><canvas aria-label="Фронт после изменений"></canvas></article>
</div>
<div class="legend">
 <span class="land">● Земля</span><span class="air">▲ Воздух</span><span>◇ Точки выхода</span>
 <span class="meta">Общий масштаб X и Z, м</span><output id="cursor"></output>
</div>
<footer>
 <p>Схема фактической симуляции, вид сверху. Состав волны, время и точки выхода совпадают.
 Контур показывает контрольную ширину каньона. Пассажиры и Тараны, идущие под землёй, исключены.</p>
 <p>У рубежей указано число целей в полосе ±12 м. <span id="widthNote">Ширина в метрах измерена по X после отсечения 5 % целей с каждого края.</span></p>
 <p>Пик выбран по сумме воздушных целей обеих записей у Z 400.
 Срезы каждые 2 с без интерполяции, последний на 205-й секунде.</p>
</footer>
</main>
<script>
const data=__REPLAY__;
const $=id=>document.getElementById(id), slider=$('slider'), play=$('play');
const canvases=[...document.querySelectorAll('canvas')], totals=document.querySelectorAll('.title span');
const colors=['#ffc375','#75e8fa'], buttons=[...document.querySelectorAll('nav button')];
let group=1, timer=null, cursor=null;
slider.max=data.frames.length-1;
slider.value=data.peak;
$('run').textContent='Смешанная волна · '+data.size.toLocaleString('ru-RU')+' особей · ключ '+data.key;

function draw(canvas,index,frame){
 const w=canvas.clientWidth,h=canvas.clientHeight,ratio=window.devicePixelRatio||1;
 if(canvas.width!==Math.round(w*ratio)||canvas.height!==Math.round(h*ratio)){
   canvas.width=Math.round(w*ratio);canvas.height=Math.round(h*ratio);
 }
 const c=canvas.getContext('2d');
 c.setTransform(ratio,0,0,ratio,0,0);c.clearRect(0,0,w,h);
 const small=w<300, scale=Math.min((h-58)/720,(w-(small?62:126))/240);
 const X=x=>w/2+x*scale, Z=z=>h/2+(330-z)*scale;
 canvas.locate=(u,v)=>[(u-w/2)/scale,330-(v-h/2)/scale];
 function line(x1,y1,x2,y2,ink){
   c.strokeStyle=ink;c.beginPath();c.moveTo(x1,y1);c.lineTo(x2,y2);c.stroke();
 }
 function label(text,x,y,align='center',ink='#adb1b5'){
   c.fillStyle=ink;c.textAlign=align;c.textBaseline='middle';c.fillText(text,x,y);
 }
 c.font=(small?'10':'12')+'px system-ui';
 const left=X(-120),right=X(120),top=Z(690),bottom=Z(-30);
 c.fillStyle='#101214';c.fillRect(left,top,right-left,bottom-top);
 for(let x=-100;x<=100;x+=50){
   line(X(x),top,X(x),bottom,x===0?'#364247':'#242b2f');
   if(!small||x%100===0) label(x,X(x),top-13);
 }
 label('X',left-9,top-13,'right');
 for(let z=0;z<=650;z+=50) line(left,Z(z),right,Z(z),'#242b2f');
 c.beginPath();
 for(const [z,x] of data.banks) c.lineTo(X(x),Z(z));
 for(const [z,,x] of [...data.banks].reverse()) c.lineTo(X(x),Z(z));
 c.closePath();c.fillStyle='#8caeaa12';c.fill();c.strokeStyle='#596767';c.stroke();
 const layers=group===2?[0,1]:[group];
 const wide=left>116;
 if(index===0&&$('widthNote').hidden===wide) $('widthNote').hidden=!wide;
 for(const z of data.gates){
   const [,a,b]=data.banks.find(row=>row[0]===z);
   const y=Z(z);
   c.fillStyle='#89d7a213';c.fillRect(X(a),Z(z+12),X(b)-X(a),24*scale);
   c.setLineDash([3,3]);line(X(a),y,X(b),y,'#649475');c.setLineDash([]);
   line(X(a),y-4,X(a),y+4,'#89d7a2');line(X(b),y-4,X(b),y+4,'#89d7a2');
   label((small?'':'Z ')+z,left-6,y,'right','#d6ded9');
   const xs=[];
   for(const g of layers){
     const points=frame[g];
     for(let i=1;i<points.length;i+=2) if(Math.abs(points[i]-z*100)<1200) xs.push(points[i-1]);
   }
   let text=String(xs.length);
   if(wide&&xs.length){
     // Use the same order statistics as stage8_front.py, in centimetres.
     xs.sort((a,b)=>a-b);
     const trim=Math.floor(xs.length/20);
     const span=(xs[xs.length-1-trim]-xs[trim])/100;
     text+=' · '+span.toFixed(2).replace('.',',')+' м';
   }
   label(text,right+6,y,'left','#a1e5b7');
 }
 for(const g of layers){
   for(const [x,z] of data.sources[g]){
     c.save();c.translate(X(x),Z(z));c.rotate(Math.PI/4);c.strokeStyle='#a2a7ad';c.strokeRect(-2,-2,4,4);c.restore();
   }
   const points=frame[g],r=Math.max(.85,Math.min(2.4,1.52*scale));
   c.fillStyle=colors[g];c.globalAlpha=.88;
   for(let i=0;i<points.length;i+=2){
     const x=X(points[i]/100),y=Z(points[i+1]/100);
     c.beginPath();
     if(g===0)c.arc(x,y,r,0,2*Math.PI);
     else{c.moveTo(x,y-1.6*r);c.lineTo(x+1.4*r,y+r);c.lineTo(x-1.4*r,y+r)}
     c.fill();
   }
   c.globalAlpha=1;
 }
 line(X(-4),Z(data.gate),X(4),Z(data.gate),'#f1f1f1');
 label('Ворота · Z '+data.gate.toFixed(1).replace('.',','),X(0),bottom+13);
 if(cursor){
   const [x,z]=cursor;
   line(X(x),top,X(x),bottom,'#ffffff66');line(left,Z(z),right,Z(z),'#ffffff66');
 }
 totals[index].textContent='В кадре '+layers.reduce((n,g)=>n+frame[g].length/2,0).toLocaleString('ru-RU');
}

function render(){
 const i=+slider.value,sec=Math.min(205,(i+1)*2);
 $('time').textContent=sec+' с';
 $('clock').textContent='В бою '+(sec+data.start)+' с';
 $('cursor').textContent=cursor?'X '+cursor[0].toFixed(1)+' · Z '+cursor[1].toFixed(1):'';
 canvases.forEach((canvas,n)=>draw(canvas,n,data.frames[i][n]));
}
function stop(){clearInterval(timer);timer=null;play.textContent='▶ Пуск'}
function select(g){
 group=g;buttons.forEach(b=>b.setAttribute('aria-pressed',+b.dataset.group===g));render();
}
buttons.forEach(b=>b.onclick=()=>select(+b.dataset.group));
slider.oninput=()=>{stop();render()};
$('peak').onclick=()=>{stop();slider.value=data.peak;select(1)};
play.onclick=()=>{
 if(timer!==null){stop();return}
 if(+slider.value===+slider.max){slider.value=0;render()}
 play.textContent='Ⅱ Пауза';
 timer=setInterval(()=>{slider.stepUp();render();if(+slider.value===+slider.max) stop()},350);
};
for(const canvas of canvases){
 canvas.onpointermove=e=>{
   const [x,z]=canvas.locate(e.offsetX,e.offsetY);
   cursor=Math.abs(x)<=120&&z>=-30&&z<=690?[x,z]:null;render();
 };
 canvas.onpointerleave=()=>{cursor=null;render()};
}
window.addEventListener('resize',render);
select(1);
</script></html>"""


if __name__ == "__main__":
    main()
