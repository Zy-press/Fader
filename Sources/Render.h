#pragma once
#include <CoreAudio/CoreAudio.h>
#include <stdatomic.h>
#include <string.h>
#include <math.h>

_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "Requires lock-free 32-bit atomics");
typedef struct {
    _Atomic(float) target;
    _Atomic(bool) received, invalid;
    // Ratio between actual output and input peaks for the last non-silent block.
    _Atomic(float) ratio;
    float current;
    unsigned channels;
} FaderDSP;

// Exactly one interleaved tap, or its two planar channels. No allocation,
// locks, logging, dispatching or Objective-C traffic on the render thread.
static inline void fader_render(FaderDSP *s, const AudioBufferList *input, AudioBufferList *output) {
    for (UInt32 i=0; i<output->mNumberBuffers; i++) {
        AudioBuffer *b=&output->mBuffers[i];
        if (b->mData) memset(b->mData,0,b->mDataByteSize);
    }
    if (!input || !input->mNumberBuffers || !output->mNumberBuffers) return;
    unsigned channels=s->channels;
    const AudioBuffer *in=input->mBuffers;
    AudioBuffer *out=output->mBuffers;
    if (channels<1 || channels>2 || input->mNumberBuffers>2 || output->mNumberBuffers>2 ||
        input->mNumberBuffers*in->mNumberChannels!=channels ||
        output->mNumberBuffers*out->mNumberChannels!=channels) {
        atomic_store_explicit(&s->invalid,true,memory_order_relaxed);
        return;
    }
    unsigned n=out->mDataByteSize/(sizeof(float)*out->mNumberChannels);
    for (unsigned i=0;i<input->mNumberBuffers;i++) {
        if (!in[i].mData) return;
        if (in[i].mNumberChannels!=in->mNumberChannels ||
            in[i].mDataByteSize < n*in[i].mNumberChannels*sizeof(float)) {
            atomic_store_explicit(&s->invalid,true,memory_order_relaxed);
            return;
        }
    }
    for (unsigned i=0;i<output->mNumberBuffers;i++) {
        if (!out[i].mData) return;
        if (out[i].mNumberChannels!=out->mNumberChannels ||
            out[i].mDataByteSize < n*out[i].mNumberChannels*sizeof(float)) {
            atomic_store_explicit(&s->invalid,true,memory_order_relaxed);
            return;
        }
    }
    if (!n) return;
    float gain=s->current, target=atomic_load_explicit(&s->target,memory_order_relaxed);
    unsigned ramp=n<256?n:256;
    float step=(target-gain)/ramp;
    float peakIn=0, peakOut=0;
    const unsigned is=in->mNumberChannels, os=out->mNumberChannels;
    const float *l=in[0].mData, *r=channels==1?l:(is==2?l+1:in[1].mData);
    float *a=out[0].mData, *b=channels==1?a:(os==2?a+1:out[1].mData);
    for (unsigned i=0;i<n;i++) {
        gain=i+1>=ramp?target:gain+step;
        float left=l[i*is],right=r[i*is];
        if (fabsf(left)>peakIn) peakIn=fabsf(left);
        if (fabsf(right)>peakIn) peakIn=fabsf(right);
        a[i*os]=left*gain;
        if(channels==2) b[i*os]=right*gain;
        float aPeak=fabsf(a[i*os]), bPeak=fabsf(b[i*os]);
        if (aPeak>peakOut) peakOut=aPeak;
        if (bPeak>peakOut) peakOut=bPeak;
    }
    s->current=target;
    if(peakIn>1e-10f) {
        atomic_store_explicit(&s->ratio,peakOut/peakIn,memory_order_relaxed);
        atomic_store_explicit(&s->received,true,memory_order_release);
    }
}
