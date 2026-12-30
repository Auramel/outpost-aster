#include <cmath>
#include <vector>
#include <unordered_map>
#include <algorithm>
using namespace std;
struct Vec {
 float x,y,z;
 Vec operator+(Vec b)const{return {x+b.x,y+b.y,z+b.z};}
 Vec operator-(Vec b)const{return {x-b.x,y-b.y,z-b.z};}
 Vec operator*(float s)const{return {x*s,y*s,z*s};}
 float dot(Vec b)const{return x*b.x+y*b.y+z*b.z;}
 Vec cross(Vec b)const{return {y*b.z-z*b.y,z*b.x-x*b.z,x*b.y-y*b.x};}
 float sq()const{return dot(*this);}
 Vec unit()const{return *this*(1.f/sqrtf(max(1.e-32f,sq())));}
};
struct UV { float x,y;};
struct Tang {Vec t;float w;};
using LL=unsigned long long;
LL key(Vec p){return (llround(p.x*1.e6)+1000000)*8796093022208ULL+(llround(p.y*1.e6))*2097152LL+llround(p.z*1.e6);}
extern "C" int frames(int v,int n,Vec* P,UV* U,unsigned* I,Vec* N,Tang* T,int recalc){
 vector<Vec> S(v),B(v);
 int nout=0;
 for(int k=0;k<n;k++){
 unsigned i=I[k*3],j=I[k*3+1],l=I[k*3+2];
 Vec a=P[j]-P[i],b=P[l]-P[i],nor=a.cross(b);
 if (nor.sq()<1.e-22f)continue;
 I[nout*3]=i;I[nout*3+1]=j;I[nout*3+2]=l;nout++;
 float u=U[j].x-U[i].x,w=U[l].x-U[i].x,r=U[j].y-U[i].y,t=U[l].y-U[i].y,det=u*t-r*w;
 Vec tx=(a*t-b*r).unit()*(det<0?-1.f:1.f),bx=(b*u-a*w).unit()*(det<0?-1.f:1.f);
 nor=nor.unit();float ai=acosf(clamp(a.unit().dot(b.unit()),-1.f,1.f));
 float aj=acosf(clamp(a.unit().dot((a-b).unit()),-1.f,1.f));
 for(auto id:{i,j,l}){
 float angle=id==i?ai:id==j?aj:max(0.f,3.14159265f-ai-aj);
 if(recalc)N[id]=N[id]+nor*angle;
 S[id]=S[id]+tx*angle;B[id]=B[id]+bx*angle;
 }}
 if(recalc){
 unordered_map<LL,Vec> avg;
 for(int i=0;i<v;i++){auto& d=avg[key(P[i])];d=d+N[i];}
 for(int i=0;i<v;i++){
 Vec o=avg[key(P[i])];if(o.dot(N[i])>=0.f&&o.sq()>1.e-11f)N[i]=o;
 }}
 for(int i=0;i<v;i++){
 Vec a=N[i].sq()<1.e-10f?Vec{0,1,0}:N[i].unit();
 Vec t=S[i]-a*a.dot(S[i]);
 if(t.sq()<1.e-7f)t=a.cross(fabsf(a.x)>.8f?Vec{0,1,0}:Vec{1,0,0});
 t=t.unit();N[i]=a;T[i]={t,a.cross(t).dot(B[i])<0?-1.f:1.f};
 }
 return nout;
}
