// Short-range vertex visibility, independent of the studio lighting.
// c++ -std=c++17 -O3 -pthread ao.cpp -o ao && ./ao scene.bin ao.bin
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <ctime>
#include <chrono>
#include <vector>
#include <thread>
#include <stdexcept>
#include <fstream>
#include <numeric>
using namespace std;

namespace {
constexpr float radius=0.040f;
constexpr float bias=0.00016f;
constexpr unsigned samples=40;
struct V {
    float x,y,z;
    float operator[](int a)const{return a==0?x:a==1?y:z;}
    V operator+(V b)const{return {x+b.x,y+b.y,z+b.z};}
    V operator-(V b)const{return {x-b.x,y-b.y,z-b.z};}
    V operator*(V b)const{return {x*b.x,y*b.y,z*b.z};}
    V operator*(float s)const{return {x*s,y*s,z*s};}
    V inverse()const{return {1.f/x,1.f/y,1.f/z};}
};
V minv(V a,V b){return {min(a.x,b.x),min(a.y,b.y),min(a.z,b.z)};}
V maxv(V a,V b){return {max(a.x,b.x),max(a.y,b.y),max(a.z,b.z)};}
float dot(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;}
V cross(V a,V b){return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}
V normalize(V v){float d=dot(v,v);return d>1.e-10f?v*(1.f/sqrt(d)):V{0,1,0};}
struct Vertex {V p,n;float u,v,c;};
struct Heading {char path[64];float tint[5];uint32_t count,faces;};
static_assert(sizeof(Heading)==92 && sizeof(Vertex)==36);
struct Triangle {V origin,e,f;};
struct Box {
    V lo{1e6f,1e6f,1e6f},hi{-1e6f,-1e6f,-1e6f};
    void include(V p){lo=minv(lo,p);hi=maxv(hi,p);}
    void include(const Box& box){lo=minv(lo,box.lo);hi=maxv(hi,box.hi);}
    float area()const{V d=hi-lo;return d.x*(d.y+d.z)+d.y*d.z;}
    bool hit(V p,V inv,float t)const {
        V a=(lo-p)*inv,b=(hi-p)*inv,m=minv(a,b),M=maxv(a,b);
        return max(max(m.x,m.y),max(m.z,bias)) <= min(min(M.x,M.y),min(M.z,t));
    }
};
struct Prim {Box bounds;V center; uint32_t index;};
struct Node {Box box;uint32_t start;uint16_t size,axis;};
vector<Vertex> input;
vector<Prim> primitives;
vector<Triangle> triangles;
vector<Node> nodes;
vector<float> output;
struct Bucket {Box b;int count=0;};
void build(unsigned node,unsigned begin,unsigned end,unsigned depth){
    Node& n=nodes[node];
    Box centroid;
    for(unsigned i=begin;i<end;++i){n.box.include(primitives[i].bounds);centroid.include(primitives[i].center);}
    const unsigned size=end-begin;
    if(size<=5 || depth>=54){n.start=begin;n.size=size;return;}
    // Binned surface-area heuristic keeps the tree shallow near nested layers.
    constexpr int bins=12;
    float best=1.e35f,sep=0;
    int axis=0;
    for(int a=0;a<3;++a){
        float low=centroid.lo[a],extent=centroid.hi[a]-low;
        if(extent<1.e-7f)continue;
        float im=bins/extent;
        Bucket b[bins];
        for(unsigned i=begin;i<end;++i){
            auto& p=primitives[i];
            auto& bin=b[min(bins-1,int((p.center[a]-low)*im))];
            ++bin.count;bin.b.include(p.bounds);
        }
        Box h;
        int count=0;
        float right[bins];
        for(int i=bins-1;i>=1;--i){
            h.include(b[i].b);count+=b[i].count;right[i]=h.area()*count;
        }
        Box l;count=0;
        for(int i=0;i<bins-1;++i){
            l.include(b[i].b);count+=b[i].count;
            if(count==0 || count==int(size))continue;
            float cost=right[i+1]+count*l.area();
            if(cost<best){best=cost;axis=a;sep=low+(i+1)/im;}
        }
    }
    auto mid=partition(primitives.begin()+begin,primitives.begin()+end,[&](const Prim& p){return p.center[axis]<sep;});
    unsigned half=unsigned(mid-primitives.begin());
    if(half==begin || half==end)half=(begin+end)/2;
    n.axis=axis;n.start=unsigned(nodes.size());unsigned left=n.start;
    nodes.resize(nodes.size()+2);
    build(left,begin,half,depth+1);
    build(left+1,half,end,depth+1);
}

float visibility(V p,V dir,V inv) {
    float t=radius;
    uint32_t stack[64]; int top=1;
    stack[0]=0;
    while(top){
        const Node& n=nodes[stack[--top]];
        if(!n.box.hit(p,inv,t))continue;
        if(!n.size){
            uint32_t near=dir[n.axis]<0.f;
            stack[top++]=n.start+1-near;
            stack[top++]=n.start+near;
            continue;
        }
        for(unsigned i=n.start;i<n.start+n.size;++i){
            const auto& tri=triangles[i];
            V q=cross(dir,tri.f);
            float det=dot(tri.e,q);
            if(abs(det)<1.e-12f)continue;
            V r=p-tri.origin;
            float invdet=1.f/det,u=dot(r,q)*invdet;
            if(u<0 || u>1)continue;
            V q2=cross(r,tri.e);
            float v=dot(dir,q2)*invdet;
            if(v<0 || u+v>1)continue;
            float d=dot(tri.f,q2)*invdet;
            if(d>=bias && d<t){
                t=d;
                if(t<.00052f)return t*(2.f/radius);
            }
        }
    }
    float d=1.f-t/radius;
    return 1.f-d*d;
}
// Fixed antipodal Fibonacci directions retain coherence across UV splits.
array<V,samples> dirs,invdirs;
float hemisphere(V p,V n,unsigned count) {
    float weight=0,light=0;
    p=p+n*bias;
    for(unsigned j=0;j<count;++j){
        unsigned i=(j*13)%samples;
        float d=dot(n,dirs[i]);
        float sign=d>=0?1.f:-1.f;
        weight+=abs(d);
        light+=abs(d)*visibility(p,dirs[i]*sign,invdirs[i]*sign);
    }
    return light/weight;
}

void process(){
    static atomic<unsigned> next{0};
    for(;;){
        unsigned start=next.fetch_add(128,memory_order_relaxed);
        if(start>=input.size())break;
        unsigned stop=min(start+128,unsigned(input.size()));
        for(unsigned i=start;i<stop;++i){
            V n=normalize(input[i].n),p=input[i].p;
            float a=hemisphere(p,n,samples);
            // Recover reversed normals only on surfaces with a clear reverse sky.
            if(a<.50f && hemisphere(p,n*(-1.f),8)>a+.20f){
                float reverse=hemisphere(p,n*(-1.f),samples);
                if(reverse>a+.14f)a=reverse;
            }
            output[i]=clamp(a,0.f,1.f);
        }
    }
}
template<typename T>void readinto(ifstream& in,T* p,size_t n=1){
    if(!in.read(reinterpret_cast<char*>(p),sizeof(T)*n))throw runtime_error("truncated scene");
}
void load(const char* path){
    ifstream in(path,ios::binary);
    uint32_t count;readinto(in,&count);
    for(unsigned i=0;i<count;++i){
        Heading h;readinto(in,&h);
        size_t k=input.size();
        if(h.count>10000000 || h.faces>10000000)throw runtime_error("invalid primitive counts");
        input.resize(k+h.count);
        readinto(in,input.data()+k,h.count);
        vector<uint32_t> indices(h.faces*3);
        readinto(in,indices.data(),indices.size());
        for(unsigned j=0;j<indices.size();j+=3){
            Box box;
            V p[3];
            for(int t=0;t<3;++t){
                if(indices[j+t]>=h.count)throw runtime_error("invalid index");
                p[t]=input[k+indices[j+t]].p;
                box.include(p[t]);
            }
            primitives.push_back({box,(p[0]+p[1]+p[2])*(1.f/3),unsigned(triangles.size())});
            triangles.push_back({p[0],p[1]-p[0],p[2]-p[0]});
        }
    }
    if(!primitives.size())throw runtime_error("empty geometry");
    nodes.reserve(primitives.size()); nodes.resize(1);
    build(0,0,unsigned(primitives.size()),0);
    vector<Triangle> sorted;
    sorted.reserve(triangles.size());
    for(const auto& p:primitives)sorted.push_back(triangles[p.index]);
    swap(triangles,sorted);vector<Prim>().swap(primitives);
    output.resize(input.size());
    for(unsigned j=0;j<samples;++j){
        double z=(j+.5)/samples,a=.213412+j*2.399963229728653,r=sqrt(1.-z*z);
        dirs[j]={float(cos(a)*r),float(sin(a)*r),float(z)};
        invdirs[j]=dirs[j].inverse();
    }
}
}
int main(int argc,char** argv){
    try{
        if(argc!=3){fprintf(stderr,"usage: ao scene.bin ao.bin\n");return 2;}
        using Clock=chrono::steady_clock;
        auto t=Clock::now();
        load(argv[1]);
        auto t1=Clock::now();
        vector<thread> workers;
        unsigned threads=clamp(thread::hardware_concurrency(),1u,8u);
        for(unsigned j=1;j<threads;++j)workers.emplace_back(process);
        process();
        for(auto& w:workers)w.join();
        ofstream out(argv[2],ios::binary);
        out.write(reinterpret_cast<const char*>(output.data()),sizeof(float)*output.size());
        out.close();
        if(!out)throw runtime_error("cannot write output");
        printf("%zu vertices, %zu triangles, %u threads, mean visibility %.3f, load+build %.3f s, total %.3f s\n",
               input.size(),triangles.size(),threads,accumulate(output.begin(),output.end(),0.)/output.size(),
               chrono::duration<double>(t1-t).count(),chrono::duration<double>(Clock::now()-t).count());
    } catch(const exception& e){fprintf(stderr,"ao: %s\n",e.what());return 1;}
}
