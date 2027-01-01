#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
enum { W=3440,H=1440 };
unsigned char a[W*H*4],b[W*H*4];
static void load_png(const char *p,unsigned char *raw){
 CFURLRef url=CFURLCreateFromFileSystemRepresentation(NULL,(const UInt8 *)p,strlen(p),0);
 CGImageSourceRef src=CGImageSourceCreateWithURL(url,NULL);
 if(!src)exit(1);
 CGImageRef img=CGImageSourceCreateImageAtIndex(src,0,NULL);
 if(!img||CGImageGetWidth(img)!=W||CGImageGetHeight(img)!=H)exit(2);
 CGColorSpaceRef rgb=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
 CGContextRef ctx=CGBitmapContextCreate(raw,W,H,8,4*W,rgb,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
 CGContextDrawImage(ctx,CGRectMake(0,0,W,H),img);
 CGContextRelease(ctx);CGColorSpaceRelease(rgb);CGImageRelease(img);CFRelease(src);CFRelease(url);
}
int main(int argc,char **argv){
 if(argc!=4)return 3;
 load_png(argv[2],a);load_png(argv[3],b);
 double error=0;int change=0,large=0;
 for(int i=0;i<4*W*H;i+=4){int worst=0;
  for(int j=0;j<3;j++){int delta=abs(a[i+j]-b[i+j]);error+=delta; if (delta>worst) worst=delta;}
  change+=worst>0;large+=worst>16;
 }
 printf("%s,%.5f,%.5f,%.5f\n",argv[1],error/(3*W*H),100.*change/(W*H),100.*large/(W*H));return 0;
}
