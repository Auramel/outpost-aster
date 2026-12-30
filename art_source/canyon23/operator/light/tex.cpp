// Field cloth for Outpost Aster. Metric, periodic UVs. No external images.
// clang++ -O3 -std=c++17 tex.cpp -lz -o tex && ./tex
// RGB8, albedo in sRGB, normal (OpenGL +Y) and ORM in linear space.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdint>
#include <fstream>
#include <vector>
#include <zlib.h>

namespace {
using U = uint32_t;
using Byte = unsigned char;
using Bytes = std::vector<Byte>;
constexpr float tau=6.28318530718f;
struct RGB {
    float r=0, g=0, b=0;
    RGB operator+(RGB v)const{return {r+v.r,g+v.g,b+v.b};}
    RGB operator*(float v)const{return {r*v,g*v,b*v};}
    RGB add(float n)const{return {r+n,g+n,b+n};}
};
template<class T> T mix(T a,T b,float s){return a*(1-s)+b*s;}
float sm(float a,float b,float x) {
    float t=std::clamp((x-a)/(b-a),0.f,1.f);
    return t*t*(3-2*t);
}
float sq(float t){return t*t;}
float frac(float v){return v-std::floor(v);}
float cyc(float x){return std::cos(tau*x);}
U scramble(U x) {
    x^=x>>16; x*=0x7feb352du; x^=x>>15; x*=0x846ca68bu;
    return x^(x>>16);
}
U rand2(int x,int y,int s){
    return scramble(U(x)*0x7f84781bu+U(y)*0xdc3e9b3bu+U(s)*0x4551417fu);
}
float unit(U i){return (i>>8)*(1.f/16777216.f);}
float grad(int x, int y, int seed, float u, float v) {
    static const std::array<float,16> dirs = [](){
        std::array<float,16> a;
        for(int i=0;i<16;++i)a[i]=cyc(i/16.f);
        return a;
    }();
    int i=rand2(x,y,seed)>>28;
    return dirs[i]*u+dirs[(i+4)&15]*v;
}
float noise(float u,float v,int nx,int ny,int s) {
    float a=frac(u)*nx, b=frac(v)*ny, x=frac(a), y=frac(b);
    int i=int(a), j=int(b), k=(i+1==nx?0:i+1), l=(j+1==ny?0:j+1);
    float t=x*x*x*(10+x*(6*x-15)), z=y*y*y*(10+y*(6*y-15));
    return 1.65f*mix(mix(grad(i,j,s,x,y),grad(k,j,s,x-1,y),t),
                     mix(grad(i,l,s,x,y-1),grad(k,l,s,x-1,y-1),t),z);
}
float flow(float x,float y,int sx,int sy,int seed){
    return noise(x,y,sx,sy,seed)+.405f*noise(x,y,sx*2,sy*2,seed+1)
           +.145f*noise(x,y,sx*4,sy*4,seed+2);
}
void put32(Bytes& dst,U n){for(int i=24;i>=0;i-=8)dst.push_back(Byte(n>>i));}
void chunk(Bytes& dst,const char* tag,const Bytes& bytes){
    put32(dst,U(bytes.size()));
    size_t off=dst.size();
    dst.insert(dst.end(),tag,tag+4);
    dst.insert(dst.end(),bytes.begin(),bytes.end());
    put32(dst,U(crc32(0,dst.data()+off,uInt(4+bytes.size()))));
}
struct Map {
    int w;
    Bytes pix;
    explicit Map(int n): w(n),pix(n*n*3){}
    void set(int x,int y,RGB p){
        int i=3*(x+y*w);
        for(float c:{p.r,p.g,p.b})pix[i++]=Byte(std::clamp(c+.5f,0.f,255.f));
    }
    RGB get(int x,int y)const{
        int i=3*((x&(w-1))+(y&(w-1))*w);
        return {float(pix[i]),float(pix[i+1]),float(pix[i+2])};
    }
    void save(const char* file,bool sub=true)const{
        Bytes hdr; put32(hdr,w);put32(hdr,w);hdr.insert(hdr.end(),{8,2,0,0,0});
        Bytes buf{137,80,78,71,13,10,26,10};
        chunk(buf,"IHDR",hdr);
        Bytes row((3*w+1)*w);
        for(int y=0;y<w;++y){
            int s=y*w*3, t=s+y;
            row[t]=sub;
            for(int i=0;i<w*3;++i)row[t+i+1]=Byte(pix[s+i]-(sub && i>2?pix[s+i-3]:0));
        }
        uLongf len=compressBound(row.size());Bytes body(len);
        if(compress2(body.data(),&len,row.data(),row.size(),6)!=Z_OK)std::abort();
        body.resize(len);
        chunk(buf,"IDAT",body);chunk(buf,"IEND",{});
        std::ofstream out(file,std::ios::binary);
        out.write(reinterpret_cast<const char*>(buf.data()),buf.size());out.flush();
        if(!out)std::abort();
        printf("%s %d x %d   %zu bytes\n",file,w,w,buf.size());
    }
};
struct Field {
    int w; std::vector<float> p;
    explicit Field(int n): w(n),p(n*n){}
    float& at(int x,int y){return p[(x&(w-1))+(y&(w-1))*w];}
    float sample(float u,float v){
        float x=frac(u)*w,y=frac(v)*w;
        return mix(mix(at(int(x),int(y)),at(int(x)+1,int(y)),frac(x)),
                   mix(at(int(x),int(y)+1),at(int(x)+1,int(y)+1),frac(x)),frac(y));
    }
    void normals(const char* filename,float scale){
        Map n(w);
        for(int y=0;y<w;++y)for(int x=0;x<w;++x){
            // Image rows go down. OpenGL tangent-space green points up.
            float a=(at(x-1,y)-at(x+1,y))*scale,b=(at(x,y+1)-at(x,y-1))*scale;
            float factor=127.5f/std::sqrt(a*a+b*b+1);
            float u=4*std::round(a*factor*.25f), v=4*std::round(b*factor*.25f);
            float z=std::sqrt(std::max(0.f,sq(127.5f)-u*u-v*v));
            n.set(x,y,RGB{u,v,z}.add(127.5f));
        }
        n.save(filename,false);
    }
    // Connected lobes of pigmented ink, in millimetres. Draw on a torus
    // before applying a small displacement to the outline of each plate.
    void daub(float x,float y,float a,float b,float rot,float ink) {
        float c=std::cos(rot), s=std::sin(rot);
        float px=w/380.f; x*=px; y*=px; a*=px; b*=px;
        int r=int(std::max(a,b)*1.6f)+1;
        for(int j=int(y)-r;j<=int(y)+r;++j)for(int i=int(x)-r;i<=int(x)+r;++i){
            float dx=i-x,dy=j-y;
            float m=std::max(0.f,1-.42f*(sq((dx*c+dy*s)/a)+sq((dy*c-dx*s)/b)));
            float& q=at(i,j);
            q=std::max(q,m*ink)+.13f*std::min(q,m*ink);
        }
    }
    void plate(U seed,int clusters,float k){
        auto r=[&](){return unit(scramble(++seed));};
        for(int i=0;i<clusters;++i){
            float x=r()*380, y=r()*380, base=(r()-.5f)*.46f, angle=base;
            int n=1+int(4*r());
            float size=k*(.43f+.74f*r());
            for(int j=0;j<n;++j){
                float a=size*(.52f+.8f*r()), b=a*(.38f+.5f*r());
                daub(x,y,a,b,angle,.93f+.20f*r());
                x+=a*(.88f+.84f*r()); y+=size*(base+.9f*(r()-.5f));
                angle=base+(r()-.5f)*1.26f;
            }
        }
    }
};
struct Layers {
    Field brown{1024},light{1024};
    Layers(){brown.plate(728,43,8.5f); light.plate(2128,54,6.6f);}
    RGB dye(float u,float v,float fibre){
        // Long, soft changes in the first ground dye remain visible within
        // individual islands. The next two inks have firmer broken edges.
        float d1=flow(u,v,3,4,43);
        float d2=flow(u,v,3,3,28);
        float x=u+.031f*flow(u,v,5,8,121);
        float y=v+.021f*flow(u,v,7,9,65);
        float green=flow(x,y,5,9,4), umber=flow(x,y,4,8,77);
        float khaki=flow(x,y,7,12,23);
        RGB ground=mix(RGB{172,144,106},RGB{201,183,148},sm(-.57f,.44f,d1));
        RGB sage=mix(RGB{111,111,72},RGB{159,161,110},sm(-.42f,.5f,d2));
        RGB sand=mix(RGB{182,156,117},RGB{216,203,166},sm(-.52f,.52f,d2));
        RGB clay=mix(RGB{121,89,67},RGB{174,141,104},sm(-.53f,.48f,d1));
        float w=flow(u,v,19,27,51);
        float h=flow(u,v,18,26,95);
        float f=noise(u,v,93,136,18)+.43f*noise(u,v,220,234,20);
        green+=w*.149f+.045f*f;
        umber+=h*.117f-.04f*f;
        khaki-=h*.16f+w*.075f+.053f*f;
        RGB color=mix(ground,sage,sm(-.095f,-.027f,green));
        color=mix(color,clay,sm(.225f,.289f,umber));
        color=mix(color,sand,sm(.365f,.435f,khaki));
        float a=u+.009f*w+.002f*f, b=v+.007f*h+.0011f*f;
        float dark=brown.sample(a,b), cream=light.sample(a,b);
        RGB d=mix(RGB{76,53,43},RGB{114,79,63},sm(-.6f,.68f,d1));
        RGB c=mix(RGB{208,194,163},RGB{237,227,201},sm(-.65f,.7f,d2));
        color=mix(color,d,sm(.538f,.654f,dark+.052f*f));
        color=mix(color,c,sm(.52f,.65f,cream-.044f*f));
        // Dust, fading on raised yarn and intermittent print abrasion.
        float wear=sm(.18f,.81f,flow(u,v,13,15,212)+.18f*f);
        color=mix(color,RGB{219,198,164},.135f*wear+.035f);
        return color.add(3.9f*f+3.f*h+2.f*w+fibre);
    }
};
void cloth(){
    constexpr int n=2048;
    Layers inks; Map a(n),orm(n/2); Field z(n);
    for(int j=0;j<n;++j)for(int i=0;i<n;++i){
        float u=(i+.5f)/n, v=(j+.5f)/n;
        float r=unit(rand2(i,j,77))*2-1;
        float dx=.085f*noise(u,v,18,47,190)+.052f*noise(u,v,115,40,191);
        float dy=.083f*noise(u,v,47,18,171)+.054f*noise(u,v,60,106,172);
        // 64 x 64 ripstop cells, eight yarns in each direction per cell.
        float x=512*u+dx, y=512*v+dy;
        float a1=cyc(x), b1=cyc(y);
        float weave=.41f*(a1+b1)+.72f*cyc(.5f*(x+y))*(a1-b1);
        float ribs=std::max(sm(.818f,1,cyc(x/8)),sm(.818f,1,cyc(y/8)));
        float slub=noise(u,v,380,34,152)+noise(u,v,26,410,151);
        float ht=.32f*weave+.18f*ribs+.09f*slub+.085f*r;
        z.at(i,j)=ht;
        float fibre=weave*5+4.3f*r+1.6f*slub+3.f*ribs;
        a.set(i,j,inks.dye(u,v,fibre));
        if((i%2+j%2)==0){
            float rough=214+13*flow(u,v,13,19,315)+5*r-12*ht;
            float ao=248+13*ht+2*slub;
            orm.set(i/2,j/2,{2*std::round(ao*.5f),2*std::round(rough*.5f),0});
        }
    }
    a.save("camo.png");
    z.normals("fabric_n.png",.31f);
    orm.save("fabric_orm.png",false);
    // Two-part matte injection moulding. Fine silica texture and a
    // low-contrast variation in the finish, kept separate from woven fibres.
    const int m=512;
    Map c(m),o(m); Field shell(m);
    for(int j=0;j<m;++j)for(int i=0;i<m;++i){
        float u=(i+.5f)/m,v=(j+.5f)/m;
        float fleck=unit(rand2(i,j,1512))*2.f-1.f;
        float s=flow(u,v,6,6,101), fine=noise(u,v,140,140,66);
        float pits=sm(.84f,1,fleck)*sm(.32f,.74f,fine);
        float powder=sm(.05f,.64f,flow(u,v,9,10,142)*.55f+noise(u,v,35,34,78)*.45f);
        c.set(i,j,RGB{157,136,104}.add(5*s+4*fine+6*fleck-17*pits+5*powder));
        o.set(i,j,{255,150+17*s+6*fine+9*fleck+12*powder,0});
        shell.at(i,j)=.10f*fleck+.068f*fine-.25f*pits;
    }
    // Radial TIR collimator facets and a small unpowered LED.
    Map lens(256);
    for(int j=0;j<256;++j)for(int i=0;i<256;++i){
        float x=(i-127.5f)/123.4f,y=(j-127.5f)/123.4f,r=hypotf(x,y),a=atan2f(y,x);
        float prism=cyc(a*20/tau+.11f*cyc(r*2))*.5f+.5f;
        float grooved=cyc(39*r)*.04f,glint=.68f+cos(a+1.6f)*.38f;
        float rim=sm(.28f,.8f,r)*(1-sm(.84f,1.f,r));
        float facets=prism*sm(.12f,.6f,r)*sm(1.f,.7f,r);
        RGB v=RGB{83,95,101}.add((54+prism*64)*rim*glint+grooved*157+13*cyc(r*5)+28*facets);
        v=mix(v,{189,194,188},sm(.77f,.84f,r)*(1-sm(.86f,.91f,r)));
        v=mix(v,{203,205,186},1-sm(.21f,.245f,r));
        v=mix(v,{226,186,98},1-sm(.115f,.135f,std::max(fabsf(x),fabsf(y))));
        lens.set(i,j,v);
    }
    lens.save("optic.png");
    shell.normals("shell_n.png",.31f);
    c.save("shell.png");o.save("shell_orm.png",false);
}
void webbing(){
    constexpr int n=512;
    Map a(n); Field z(n);
    for(int j=0;j<n;++j)for(int i=0;i<n;++i){
        float u=(i+.5f)/n,v=(j+.5f)/n;
        float r=unit(rand2(i,j,675))*2-1;
        float x=u*136+.065f*noise(u,v,16,7,51);
        float y=v*86+.11f*noise(u,v,8,26,24);
        float warp=cyc(x),weft=cyc(y);
        float tie=cyc(x*.5f+y*.5f);
        float roll=.56f*warp+.34f*weft+.32f*tie*(warp-weft);
        float grain=noise(u,v,123,4,13)+.6f*noise(u,v,213,16,24);
        float slub=noise(u,v,15,123,63);
        float tone=sm(-.47f,.52f,flow(u,v,4,3,30));
        RGB c=mix(RGB{123,106,78},RGB{155,139,105},tone);
        a.set(i,j,c.add(roll*14+grain*10+slub*4+r*5));
        z.at(i,j)=roll*.45f+grain*.07f+slub*.09f+r*.055f;
    }
    a.save("web.png");
    z.normals("web_n.png",.48f);
}
}
int main(){cloth();webbing();}
