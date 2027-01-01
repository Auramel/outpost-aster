// Outpost Aster · original orbital armour. No external images, fonts or meshes.
// From the project root, inside an oa_workspace lease:
// c++ -std=c++17 -O3 -ffp-contract=off art_source/menu_orbit/plates.cpp -lz -o "$OA_TASK_DIR/plates"
// "$OA_TASK_DIR/plates" assets/art/materials
#include <algorithm>
#include <string>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <vector>
#include <zlib.h>

namespace {
using namespace std;
constexpr int N = 1024;
constexpr int mask = N - 1;
using Byte = unsigned char;
using Bytes = vector<Byte>;

float sat(float v) { return clamp(v, 0.f, 1.f); }
float mix(float a, float b, float t) { return a + (b-a)*t; }
float smooth(float v) { v = sat(v); return v*v*(3-2*v); }
Byte byte_of(float v) { return Byte(clamp(v + .5f, 0.f, 255.f)); }

float noise(int x, int y, int seed) {
    uint32_t v = uint32_t(x)*0xd168aae3u + uint32_t(y)*0xaf723597u + uint32_t(seed)*0x9e3779b9u;
    v ^= v >> 16;
    v *= 0x7feb352du;
    v ^= v >> 15;
    v *= 0x846ca68bu;
    v ^= v >> 16;
    return (v >> 8) * (1.f / 16777216.f);
}

// A toroidal field for waterlines in the coating, impact wear and brushed metal.
float field(float x, float y, int sx, int sy, int seed) {
    x /= sx;
    y /= sy;
    int a = floor(x), b = floor(y);
    auto tap = [&](int i, int j) { return noise(i & (N/sx-1), j & (N/sy-1), seed); };
    float u = smooth(x-a), v = smooth(y-b);
    return mix(mix(tap(a,b), tap(a+1,b), u), mix(tap(a,b+1), tap(a+1,b+1), u), v) - .5f;
}

// Each band has its own pitch. Jog shared edges first so adjoining plates
// have complementary mitres, then clip selected corners over the underframe.
const vector<vector<int>> ends {
    {122,197,362,517,584,752,876,1024},
    {166,249,407,509,686,828,929,1024},
    {85,160,287,374,516,656,748,841,1024},
    {117,270,375,446,601,705,805,921,1024},
    {166,303,399,515,652,735,823,946,1024},
    {115,195,288,443,588,711,879,1024},
    {73,232,414,537,664,784,926,1024},
    {130,226,356,481,609,688,769,910,1024},
    {100,284,353,481,572,648,811,918,1024}
};
constexpr int rows[] = {0,147,233,324,465,552,700,780,917,1024};

float jog(float v, int id, int period) {
    if (noise(id,0,3) < .41f) return 0.f;
    float t = fmod(v + period*(1+noise(id,3,7)), float(period));
    float ramp = min(t, period-t) - period*.2f;
    return clamp(ramp, 0.f, 6.f+15.f*noise(id,8,2)) * (noise(id,2,6) > .5f ? 1.f : -1.f);
}

struct Paint {
    float albedo, height, roughness;
    void coat(float alpha, float shade, float relief, float grain) {
        albedo = mix(albedo, shade, alpha);
        height = mix(height, relief, alpha);
        roughness = mix(roughness, grain, alpha);
    }
};

// Signed inside distance. A one-texel footprint smooths even the finest labels.
float box(float x, float y, float w, float h, float cut=0) {
    float u = w-abs(x), v = h-abs(y);
    return min({u,v,(u+v-cut)*.7071f});
}
float cover(float d) { return sat(.5f+d); }

void access(Paint& p, int id, float x, float y, float w, float h, float coat) {
    bool grille = id == 2 || id == 21 || id == 45 || id == 66 || id == 75;
    bool port = id == 13 || id == 30 || id == 51 || id == 78;
    if (!grille && !port && noise(id,32,1) < .78f) return;
    if (noise(id,24,1) < .38f) {
        swap(x,y);
        swap(w,h);
    }
    float a = min(w*.25f, grille ? 32.f : port ? 20.f : 27.f);
    float b = min(h*.20f, grille ? 15.f : port ? 13.f : 18.f);
    x -= (w*.5f-a-23)*(noise(id,25,1) < .5f ? -.78f : .85f);
    y -= (h*.5f-b-21)*(noise(id,26,1) < .5f ? -.77f : .64f);
    float edge = box(x,y,a,b,grille ? 2 : 5);
    if (edge < -7) return;
    p.coat(.25f*cover(edge+5),coat-34,-.16f,170);
    if (grille || port) {
        float frame = box(x,y,a+4,b+4,6);
        p.coat(cover(.48f-abs(frame)),128,-.36f,186);
        p.coat(cover(1.25f-hypotf(abs(x)-a+2,abs(y)-b-1.6f)),86,-.52f,174);
    }
    p.coat(cover(edge+1.6f),coat-26,-.12f,151);
    p.coat(cover(edge+.4f),104,-.75f,180);
    p.coat(cover(edge-.9f),coat-10,-.04f,120);
    float inner = box(x,y,a-3.7f,b-3.7f,grille ? 1 : 3);
    if (grille) {
        p.coat(cover(inner),44,-1.7f,175);
        // Parallel louvres sit below a raised central mullion.
        float blade = abs(remainder(x + .18f*y,4.3f));
        p.coat(cover(inner-.8f)*cover(.92f-blade),129,-.72f,103);
        p.coat(cover(inner)*cover(1.45f-abs(x)),coat-22,-.08f,127);
    } else {
        if (port) {
            p.coat(cover(inner),62,-1.25f,183);
            p.coat(cover(inner-1.6f),114,-.64f,119);
        }
        if (noise(id,2,7) > .6f) {
            float line = box(x,y,a-5,b-3.5f,4);
            p.coat(cover(.44f-abs(line)),142,-.42f,171);
            p.coat(cover(box(x,y,a-6.5f,b-5,3)),port ? 96 : coat-15,-.34f,146);
        }
        float latch = box(abs(x)-a+6.6f,y,1.8f,3.8f,.8f);
        p.coat(cover(latch),71,-.79f,160);
        p.coat(cover(latch-1.1f),173,-.32f,98);
        p.coat(cover(box(x,y,a*.32f,1.24f)),port ? 70 : 149,-.33f,156);
        for (int i=0; i<3; ++i)
            p.coat(cover(box(x-a*.21f+3*i,y+4.4f,.55f,.65f)),184,-.14f,148);
    }
}

Paint armour(float x, float y) {
    // Offset both tile boundaries through panel interiors.
    x = fmod(x+57,N);
    y = fmod(y+31,N);
    y = fmod(y+N-jog(x,44,512)*smooth((80-min(y,N-y))/51.f),N);
    int row = 0;
    for (; row<8 && y>=rows[row+1]+jog(x,row+1,256); ++row) {}
    float t = y - rows[row] - (row ? jog(x,row,256) : 0);
    float b = rows[row+1] + (row<8 ? jog(x,row+1,256) : 0) - y;
    float deck_x = x;
    x = fmod(x+row*397,N);
    const auto& edges = ends[row];
    auto offset = [&](int k) {
        return k>0 && k<int(edges.size()) ? jog(y,112+row*10+k,128) : 0.f;
    };
    float l = x-offset(0);
    int col = 0;
    for (; col<int(edges.size())-1; ++col) {
        float next = x-edges[col]-offset(col+1);
        if (next < 0) break;
        l = next;
    }
    float r = edges[col]+offset(col+1)-x;
    int id = row*10 + col;
    float w = edges[col] - (col ? edges[col-1] : 0);
    float h = rows[row+1] - rows[row];
    float u = x-edges[col]+.5f*w, v = y-rows[row]-.5f*h;
    float cut = noise(id,3,9) > .72f ? 5.f+noise(id,1,6)*6 : 1.4f;
    float d = min({l,r,t,b,(l+t-cut)*.7071f,(r+b-cut)*.7071f});
    float dust = field(x,y,16,16,20)*.65f + field(x,y,4,4,36)*.35f;
    float chip = field(x,y,2,2,9);
    float grain = field(x,y,1,1,31);
    float spread = field(x,y,64,64,17);
    float brushed = field(x,y,16,1,12);
    float tint = 239 + 18*(noise(id,1,10)-.5f) + 10*(noise(id,3,4)-.5f);
    float finish = 142 + 30*(noise(id,2,1)-.5f);
    float ledge = .55f*(noise(id,4,1)-.5f);
    float seal = .57f + .22f*(row==3 || col==2);
    float shoulder = smooth((d-seal+.28f)*.61f);
    float dirt = expf(-max(d,0.f)*.17f)*max(0.f,23+76*dust+38*chip+9*brushed);
    Paint p{mix(63,tint,cover(d-seal))-dirt, mix(-1.26f,0,shoulder), mix(185,finish,shoulder)};
    // Slight chipping along the bevel, exposing a smoother substrate.
    float lip = cover(1.f-abs(d-2));
    p.coat(lip*sat(8*chip+4*dust+3*grain-1.6f),151,-.27f,86);
    if (d>2) {
        // A sparse second lip, the keeper rail and the stamped socket for a dog.
        if (noise(id,3,7)>.70f) {
            float slot = cover(.46f-abs(d-8));
            p.coat(slot,159,-.44f,164);
            if (d>8) p.coat(.43f,tint-7,-.24f,finish-9);
        }
        // A rigid fitting cannot bend around a jog in the seal.
        bool upper = noise(id,4,0)>.5f;
        int line = row + !upper;
        float center = fmod(deck_x - u + N,N);
        auto border = [&](float at) {
            return line==0 || line==9 ? 0.f : jog(at,line,256);
        };
        bool straight = abs(border(center-20)-border(center)) < .1f &&
                        abs(border(center+20)-border(center)) < .1f;
        float e = upper ? t : b;
        if (noise(id,1,7)>.64f && w>95 && straight) {
            float face = box(u,e-9,19,4,2.5f);
            p.coat(cover(face+1),102,-.63f,181);
            p.coat(cover(face),tint-17,.05f,121);
            p.coat(cover(box(u,e-9,13,1.7f)),92,-.52f,158);
            p.coat(cover(box(u,e-9,9,.76f)),186,-.11f,110);
            p.coat(cover(1.2f-hypotf(abs(u)-16,e-9)),107,-.66f,156);
        }
        if (noise(id,7,5)>.74f && h>85 && (col==0 || noise(112+row*10+col,0,3)<.41f)) {
            float race = box(l-8,v,3,17,2);
            p.coat(cover(race),150,-.41f,181);
            p.coat(cover(race-.92f),tint-6,.16f,137);
            p.coat(cover(box(l-8,abs(v)-11,1.2f,3)),97,-.44f,154);
        }
        access(p,id,u,v,w,h,tint);
        // Flush fasteners. Only the longer runs receive intermediate studs.
        float side = min(l,r), end = min(t,b);
        float dx = abs(side-5.6f), dy = abs(end-5.6f);
        if (w>124 && noise(id,0,6)>.38f) dx = min(dx,abs(u));
        if (h>104 && side<10 && noise(id,8,2)>.45f) dy = min(dy,abs(v));
        float radial = sqrt(dx*dx+dy*dy);
        p.coat(cover(1.86f-radial),128,-.56f,173);
        p.coat(cover(1.09f-radial),211,.09f,102);
        p.coat(cover(.48f-radial),97,-.45f,185);
        // Paired recessed hinge pockets and narrow service stencils.
        if (noise(id,3,8)>.57f && w>110) {
            float pocket = box(abs(u)-.22f*w,t-5.7f,6,2.1f,1);
            p.coat(cover(pocket),93,-.62f,176);
            p.coat(cover(pocket-1.1f),182,-.22f,114);
        }
        if (noise(id,7,0)>.32f && b<15 && side>12 && side<36 && (l<r)==(noise(id,4,7)>.5f)) {
            float q = side-14;
            float line = box(q-6,b-7,6,.74f);
            for (int j=0;j<4+int(noise(id,2,9)*5);++j)
                line = max(line,box(q-2.6f*j,b-10,.66f,1.3f*noise(id,j,19)+.17f));
            p.albedo = mix(p.albedo,118,cover(line));
        }
    }
    // Fine scores taper at both ends. Coordinates are local to the plate.
    for (int i=0;i<5;++i) {
        float along = u - w*(noise(id,i,44)-.5f);
        float across = v - h*(noise(id,i,35)-.5f) - along*(noise(id,i,30)-.5f)*.89f;
        float reach = sat(1-abs(along)/(4+21*noise(id,i,83)));
        float scrape = reach*sat(1-abs(across)*1.44f)*sat(2+chip*6)*sat(d-2);
        p.albedo -= 33*scrape;
        p.height -= .12f*scrape;
        p.roughness -= 45*scrape;
    }
    p.height += ledge*shoulder + .031f*dust + .022f*grain + .016f*brushed;
    p.albedo += 6*spread + 10*dust + 4*grain + 3*brushed;
    p.roughness += 26*spread + 22*dust + 12*grain + 14*brushed + .5f*dirt;
    return p;
}

// PNG with horizontal differencing. RGB albedo, OpenGL tangent-space normals
// and linear single-channel roughness, with no colour profiles on data maps.
void word(Bytes& dest, uint32_t n) {
    for (int i=24; i>=0; i-=8) dest.push_back(Byte(n >> i));
}
void chunk(Bytes& dest, const char* type, const Bytes& data) {
    word(dest,data.size());
    size_t start = dest.size();
    dest.insert(dest.end(),type,type+4);
    dest.insert(dest.end(),data.begin(),data.end());
    word(dest,crc32(0,dest.data()+start,data.size()+4));
}
void save(const string& path, const Bytes& pixels, int channels) {
    Bytes raw, png{137,80,78,71,13,10,26,10}, header;
    word(header,N);
    word(header,N);
    header.insert(header.end(), {8,Byte(channels==1 ? 0 : 2),0,0,0});
    chunk(png,"IHDR",header);
    for (int y=0,i=0; y<N; ++y) {
        raw.push_back(1);
        for (int j=0; j<N*channels; ++j,++i)
            raw.push_back(pixels[i] - (j<channels ? 0 : pixels[i-channels]));
    }
    uLongf length = compressBound(raw.size());
    Bytes z(length);
    if (compress2(z.data(),&length,raw.data(),raw.size(),9)!=Z_OK) throw runtime_error("deflate");
    z.resize(length);
    chunk(png,"IDAT",z);
    chunk(png,"IEND",{});
    ofstream out(path,ios::binary);
    out.write(reinterpret_cast<const char*>(png.data()),png.size());
    out.close();
    if (!out) throw runtime_error(path);
    cout<<path<<" "<<png.size()<<" bytes\n";
}
}

int main(int argc, char** argv) {
    if (argc!=2) return 2;
    string prefix = string(argv[1]) + "/orbital_plating";
    vector<Paint> tile(N*N,Paint{});
    for (int y=0; y<N; ++y) for (int x=0; x<N; ++x) {
        auto& dst = tile[y*N+x];
        for (float dy : {.25f,.75f}) for (float dx : {.25f,.75f}) {
            auto p = armour(x+dx,y+dy);
            dst.albedo += p.albedo*.25f;
            dst.height += p.height*.25f;
            dst.roughness += p.roughness*.25f;
        }
    }
    auto height = [&](int x, int y) { return tile[(y&mask)*N+(x&mask)].height; };
    Bytes base, normal, rough;
    double mean = 0;
    for (int y=0; y<N; ++y) for (int x=0; x<N; ++x) {
        const auto& p = tile[y*N+x];
        auto gray = byte_of(p.albedo);
        mean += gray;
        base.insert(base.end(),{gray,gray,gray});
        rough.push_back(byte_of(p.roughness));
        float a = (height(x-1,y)-height(x+1,y))*.62f;
        float b = (height(x,y+1)-height(x,y-1))*.62f;
        float s = 127.5f/sqrt(1+a*a+b*b);
        normal.insert(normal.end(),{byte_of(127.5f+s*a),byte_of(127.5f+s*b),byte_of(127.5f+s)});
    }
    cout<<"Mean sRGB "<<mean/(N*N)<<"\n";
    save(prefix+".png",base,3);
    save(prefix+"_normal.png",normal,3);
    save(prefix+"_roughness.png",rough,1);
}
