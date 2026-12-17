#pragma once
#include <CoreAudio/CoreAudio.h>
#include <sys/types.h>
typedef struct FaderRoute FaderRoute;
FaderRoute *fader_open(const AudioObjectID *ids, unsigned count, AudioObjectID device, float level, OSStatus *error);
void fader_gain(FaderRoute *route, float level);
void fader_close(FaderRoute *route);
float fader_ratio(FaderRoute *route);
bool fader_received(FaderRoute *route);
bool fader_invalid(FaderRoute *route);
int fader_path(pid_t pid, char *path, int size);
