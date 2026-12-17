#include "../Sources/Render.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#define N 512
typedef struct {UInt32 n;AudioBuffer buf[2];} Pair;
static void exercise(unsigned ch,unsigned is,unsigned os,float gain){
    float a[N*2]={0},b[N]={0},c[N*2]={0},d[N]={0};
    Pair in={ch/is,{{is,N*is*sizeof(float),a},{1,N*sizeof(float),b}}};
    Pair out={ch/os,{{os,N*os*sizeof(float),c},{1,N*sizeof(float),d}}};
    for(int i=0;i<N;i++) {
        a[i*is]=0.625f;
        if(is==2)a[i*is+1]=-0.875f;else b[i]=-0.875f;
    }
    FaderDSP state={.channels=ch,.target=gain,.current=gain};
    fader_render(&state,(AudioBufferList*)&in,(AudioBufferList*)&out);
    assert(state.received && !state.invalid);
    assert(fabsf(state.ratio-gain)<1e-6f);
    for(int i=0;i<N;i++){
        assert(c[i*os]==0.625f*gain);
        if(ch==2)assert((os==2?c[i*os+1]:d[i])==-0.875f*gain);
    }
    state.target=0;
    fader_render(&state,(AudioBufferList*)&in,(AudioBufferList*)&out);
    for(int i=1;i<N;i++) assert(c[i*os]<=c[(i-1)*os] && c[i*os]>=0);
    assert(c[255*os]==0 && c[(N-1)*os]==0);
    fader_render(&state,(AudioBufferList*)&in,(AudioBufferList*)&out);
    assert(state.ratio==0);
    state.target=1;
    fader_render(&state,(AudioBufferList*)&in,(AudioBufferList*)&out);
    for(int i=1;i<N;i++) assert(c[i*os]>=c[(i-1)*os] && c[i*os]<=0.625f);
    assert(c[(N-1)*os]==0.625f);
    in.buf[0].mDataByteSize=4;
    fader_render(&state,(AudioBufferList*)&in,(AudioBufferList*)&out);
    assert(state.invalid);
    for(int i=0;i<N*os;i++)assert(c[i]==0);
    if(os==1 && ch==2)for(int i=0;i<N;i++)assert(d[i]==0);
}
int main(void){
    for(unsigned ch=1;ch<=2;ch++)
        for(unsigned is=1;is<=ch;is++)
            for(unsigned os=1;os<=ch;os++)
                for(unsigned i=0;i<=100;i++)exercise(ch,is,os,i/100.f);
    puts("PASS: 505 combinations, 0–100%, stereo and mono, ramps, malformed input.");
}
