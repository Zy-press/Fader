#import <Foundation/Foundation.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <libproc.h>
#import "Audio.h"
#import "Render.h"

int fader_path(pid_t pid, char *path, int size) {return proc_pidpath(pid,path,size);}
struct FaderRoute {
    FaderDSP dsp;
    AudioObjectID tap,aggregate;
    AudioDeviceIOProcID io;
    bool started;
};

static OSStatus render(AudioObjectID d,const AudioTimeStamp *now,const AudioBufferList *in,
                       const AudioTimeStamp *inTime, AudioBufferList *out,const AudioTimeStamp *outTime,void *context) {
    FaderRoute *r=context;
    if(out) fader_render(&r->dsp,in,out);
    return noErr;
}
static OSStatus readValue(AudioObjectID id,UInt32 key,UInt32 scope,void *value,UInt32 size){
    AudioObjectPropertyAddress a={key,scope,kAudioObjectPropertyElementMain};
    return AudioObjectGetPropertyData(id,&a,0,NULL,&size,value);
}
static bool pcm(AudioStreamBasicDescription fmt) {
    return fmt.mFormatID==kAudioFormatLinearPCM && (fmt.mFormatFlags & kAudioFormatFlagIsFloat) &&
        fmt.mBitsPerChannel==32 && fmt.mChannelsPerFrame>=1 && fmt.mChannelsPerFrame<=2;
}
static bool streamOK(AudioObjectID obj,UInt32 scope,AudioStreamBasicDescription source){
    AudioObjectPropertyAddress addr={kAudioDevicePropertyStreams,scope,0};
    UInt32 bytes=0;
    if(AudioObjectGetPropertyDataSize(obj,&addr,0,NULL,&bytes) || bytes!=sizeof(AudioObjectID))return false;
    AudioObjectID stream=0;
    AudioStreamBasicDescription fmt={0};
    return !readValue(obj,addr.mSelector,scope,&stream,sizeof stream) &&
        !readValue(stream,kAudioStreamPropertyVirtualFormat,kAudioObjectPropertyScopeGlobal,&fmt,sizeof fmt) &&
        pcm(fmt) && fmt.mChannelsPerFrame==source.mChannelsPerFrame && fmt.mSampleRate==source.mSampleRate;
}
void fader_gain(FaderRoute *r,float level) {
    atomic_store_explicit(&r->dsp.target,fminf(1,fmaxf(0,level)),memory_order_relaxed);
}
float fader_ratio(FaderRoute *r){return atomic_load_explicit(&r->dsp.ratio,memory_order_relaxed);}
bool fader_received(FaderRoute *r){return atomic_load_explicit(&r->dsp.received,memory_order_acquire);}
bool fader_invalid(FaderRoute *r){return atomic_load_explicit(&r->dsp.invalid,memory_order_relaxed);}

void fader_close(FaderRoute *r){
    if(!r)return;
    if(r->started) AudioDeviceStop(r->aggregate,r->io);
    OSStatus ioError=r->io?AudioDeviceDestroyIOProcID(r->aggregate,r->io):0;
    OSStatus aggError=r->aggregate?AudioHardwareDestroyAggregateDevice(r->aggregate):0;
    if(r->tap) AudioHardwareDestroyProcessTap(r->tap);
    // Preserve callback storage if both teardown calls failed.
    if(!ioError || !aggError) free(r);
}

static OSStatus startRoute(FaderRoute *r, const AudioObjectID *ids,unsigned count,AudioObjectID dev) {
    const UInt32 global=kAudioObjectPropertyScopeGlobal;
    CFStringRef raw=NULL;
    OSStatus err=readValue(dev,kAudioDevicePropertyDeviceUID,global,&raw,sizeof raw);
    if(err || !raw)return err?:kAudioHardwareBadDeviceError;
    NSString *uid=CFBridgingRelease(raw);
    NSMutableArray *processes=[NSMutableArray array];
    for(unsigned i=0;i<count;i++) [processes addObject:@(ids[i])];
    if(!count) return kAudioHardwareBadObjectError;
    // Restrict the tap to this device, so explicitly routed streams stay put.
    CATapDescription *desc=[[CATapDescription alloc] initWithProcesses:processes andDeviceUID:uid withStream:0];
    desc.exclusive=NO;
    desc.name=@"Fader";
    desc.privateTap=YES;
    desc.muteBehavior=CATapMutedWhenTapped;
    err=AudioHardwareCreateProcessTap(desc,&r->tap);
    if(err)return err;
    AudioStreamBasicDescription fmt={0};
    err=readValue(r->tap,kAudioTapPropertyFormat,global,&fmt,sizeof fmt);
    if(err || !pcm(fmt))return err?:kAudioDeviceUnsupportedFormatError;
    r->dsp.channels=fmt.mChannelsPerFrame;
    NSDictionary *cfg=@{
        @kAudioAggregateDeviceNameKey:@"Fader • Mix",
        @kAudioAggregateDeviceUIDKey:[@"studio.zypress.fader." stringByAppendingString:NSUUID.UUID.UUIDString],
        @kAudioAggregateDeviceIsPrivateKey:@YES,
        @kAudioAggregateDeviceIsStackedKey:@NO,
        @kAudioAggregateDeviceMainSubDeviceKey:uid,
        @kAudioAggregateDeviceSubDeviceListKey:@[@{ @kAudioSubDeviceUIDKey:uid, @kAudioSubDeviceInputChannelsKey:@0 }],
        @kAudioAggregateDeviceTapAutoStartKey:@NO,
        @kAudioAggregateDeviceTapListKey:@[@{ @kAudioSubTapUIDKey:desc.UUID.UUIDString, @kAudioSubTapDriftCompensationKey:@YES }]
    };
    err=AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)cfg,&r->aggregate);
    if(err)return err;
    // Fail closed on duplex devices that expose extra input streams. Never
    // route an arbitrary hardware input to speakers.
    bool ready=false;
    for(unsigned i=0;i<12;i++){
        if(streamOK(r->aggregate,kAudioObjectPropertyScopeInput,fmt) &&
           streamOK(r->aggregate,kAudioObjectPropertyScopeOutput,fmt)){ready=true;break;}
        usleep(10000);
    }
    if(!ready)return kAudioDeviceUnsupportedFormatError;
    err=AudioDeviceCreateIOProcID(r->aggregate,render,r,&r->io);
    if(err)return err;
    err=AudioDeviceStart(r->aggregate,r->io);
    r->started=!err;
    return err;
}

FaderRoute *fader_open(const AudioObjectID *ids,unsigned count,AudioObjectID dev,float level,OSStatus *error){
    @autoreleasepool {
        FaderRoute *r=calloc(1,sizeof *r);
        if(!r){*error=memFullErr;return NULL;}
        atomic_init(&r->dsp.received,false);
        atomic_init(&r->dsp.invalid,false);
        atomic_init(&r->dsp.ratio,0);
        atomic_init(&r->dsp.target,level);
        r->dsp.current=level;
        *error=startRoute(r,ids,count,dev);
        if(*error){fader_close(r);return NULL;}
        return r;
    }
}
