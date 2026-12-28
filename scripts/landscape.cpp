// Original procedural landscape. All animation phases are periodic in t.
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>
using namespace std;
struct RGB {
    float r,g,b;
    RGB operator+(RGB v)const{return {r+v.r,g+v.g,b+v.b};}
    RGB operator*(float f)const{return {r*f,g*f,b*f};}
};
float hash2(int x,int y){
    unsigned n=x*1597334677u+y*3812015801u;
    n=(n^(n>>16))*2246822519u;
    return (n^(n>>13))/4294967296.f;
}
float mixf(float a,float b,float x){return a+(b-a)*x;}
float smooth(float x){return x*x*(3-2*x);}
float noise(float x,float y){
    int i=floorf(x),j=floorf(y);
    float a=smooth(x-i),b=smooth(y-j);
    return mixf(mixf(hash2(i,j),hash2(i+1,j),a),mixf(hash2(i,j+1),hash2(i+1,j+1),a),b);
}
float sq(float x){return x*x;}
constexpr int W=1920,H=1080,L=686;
RGB base[H][W],sky[L][W];
unsigned char pixels[H][W][3];
bool rain;
void landscape(){
    for(int i=0;i<W;i++){
        float x=float(i)/W;
        for(int j=0;j<L;j++){
            float y=float(j)/L;
            float cloud=noise(6*x,12*y)*.68+noise(17*x,30*y)*.24+noise(68*x,100*y)*.08;
            float glow=expf(-sq((x-.59f)*3)-sq((y-.9f)*3));
            RGB c=rain?RGB{33,45,68}+RGB{140,152,152}*(y*(.4+cloud))+RGB{95,63,38}*glow:
                RGB{4,8,28}+RGB{22,58,87}*(y*y)+RGB{150,75,78}*(glow*.84)+RGB{15,15,34}*cloud;
            base[j][i]=c;
        }
    }
    if(!rain) for(int s=0;s<2400;s++){
        int i=hash2(s,19)*(W-10)+5,j=hash2(s,29)*(L-12)+6;
        float k=hash2(s,38);
        for(int b=-4;b<=4;b++)for(int a=-4;a<=4;a++)
            base[j+b][i+a]=base[j+b][i+a]+RGB{200,226,255}*(k*k*expf(-(a*a+b*b)/(.2f+k*k)));
    }
    for(int m=0;m<5;m++)for(int i=0;i<W;i++){
        float x=float(i)/W;
        float h=124+74*cosf(x*5+.62*m)+65*cosf(x*14+4*m);
        for(int k=1;k<=128;k*=2)h+=150*(noise(8*k*x,m+87)-.5f)/powf(k,.85f);
        h*=1.f-.13f*m;
        if(m>=2) h*=clamp((abs(x-.52f)-.025f*m)*3,0.f,1.f);
        int edge=L-max(0,int(h-9*m));
        float haze=(4-m)*.25f;
        RGB ridge=RGB{4,11,20}+(rain?RGB{99,119,126}:RGB{56,68,93})*haze;
        for(int j=edge;j<L;j++){
            float crag=noise(i*.031f+j*.013f,j*.009f)+.35f*noise(i*.19f,j*.08f);
            float snow=m<2?clamp((h-144)/60.f-(j-edge)*.02f+crag-1,0.f,1.f):0;
            base[j][i]=ridge+RGB{94,92,104}*snow+RGB{14,23,28}*((j-edge)/250.f);
            base[j][i].r=-base[j][i].r;
        }
        if(m>=2 && h>10*m && hash2(i,m)<.26){
            int size=(2+hash2(i,17)*hash2(i,21)*12)*(m-1);
            for(int j=0;j<size+4;j++){
                int width=j*(.06f+hash2(i,j)*.15f);
                for(int b=max(0,i-width);b<=min(W-1,i+width);b++)
                    base[edge-size+j][b]={-ridge.r,ridge.g,ridge.b};
            }
        }
    }
}
void render(float t){
    for(int i=0;i<W;i++){
        float x=float(i)/W;
        float arch=.46f+.13f*sinf(6*x+t)+.047f*sinf(15*x-t)+.014f*sinf(42*x+2*t);
        float ray=.23f+.45f*noise(28*x+sin(t),cos(t))+.32f*noise(195*x+5*sin(t),2*cos(t));
        for(int j=0;j<L;j++){
            RGB c=base[j][i];
            if(c.r<0)c.r=-c.r;
            else if(!rain){
                float d=arch-float(j)/L;
                float intensity=ray*expf(-fabsf(d)*(d>0?5:34))*(.7f+.3f*sinf(x*12-t));
                c=c+RGB{16,229,136}*intensity+RGB{90,25,118}*(ray*expf(-sq((d-.22f)*6)));
            }
            sky[j][i]=c;
        }
    }
    for(int j=0;j<H;j++)for(int i=0;i<W;i++){
        RGB c;
        if(j<L)c=sky[j][i];
        else{
            float y=float(j-L)/(H-L);
            float wave=noise(i*.012f,300*y+sin(t*3))+noise(i*.003f+cos(t),63*y+sin(t*2))-1;
            int k=clamp(int(L-1-(j-L)*1.32f+wave*(15+210*y)),0,L-1);
            c=sky[k][i]*(.75f-.36f*y)+RGB{8,18,24}*(wave+.5f);
        }
        float vignette=1-.28f*sq((i-W*.5f)/(W*.5f))-.18f*sq((j-H*.5f)/(H*.5f));
        float grain=hash2(i,j)*2-1;
        float channels[]={c.r,c.g,c.b};
        for(int a=0;a<3;a++)pixels[j][i][a]=clamp(channels[a]*vignette+grain,0.f,255.f);
    }
    if(rain)for(int s=0;s<4200;s++){
        float depth=hash2(s,0);
        float pos=t/6.283185307f*(18+int(depth*30))+hash2(s,3);
        int y=(pos-floorf(pos))*(H+60)-30;
        int x=hash2(s,8)*(W+256)-y*.19f;
        for(int a=0;a<7+depth*22;a++){
            int b=x-a*.19f;
            if(y+a>=0&&y+a<H&&b>=0&&b<W)
                for(auto &v:pixels[y+a][b])v=min(255,int(v+4+depth*depth*28));
        }
    }
    fwrite(pixels,1,sizeof pixels,stdout);
}
int main(int argc,char**argv){
    rain=atoi(argv[1]);
    landscape();
    int n=atoi(argv[2]);
    for(int frame=0;frame<n;frame++)render(6.283185307f*frame/n);
}
