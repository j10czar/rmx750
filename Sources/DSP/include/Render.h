#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct Mixer Mixer;
Mixer *mixCreate(double rate);
void mixDestroy(Mixer *m);
// Replace samples only while the output unit is stopped. PCM is mono at 44.1
// kHz.
void mixSample(Mixer *m, int slot, const float *data, int count);
int mixStart(Mixer *m, uint32_t device);
void mixStop(Mixer *m);
// Single producer. Values follow the engine order, pitch is in semitones.
// beatTime is a monotonic timestamp or zero for free running.
int mixSend(Mixer *m, double bpm, int division, int drum, const double *values,
            int hit, int kill, double beatTime, int barIndex);
void mixRender(Mixer *m, float *out, int frames, double hostTime);
int mixBeat(Mixer *m);
uint64_t mixFrames(Mixer *m);
#ifdef __cplusplus
}
#endif
