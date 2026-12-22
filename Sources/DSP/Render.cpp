#include "Render.h"
#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/HostTime.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <vector>

using namespace std;
namespace {
constexpr double tau = 2 * M_PI;
struct Random {
  uint32_t x;
  double next() {
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    return x / 2147483648.0 - 1;
  }
};

// Generate the built-in kit once, away from the render thread.
vector<float> synth(int slot) {
  vector<float> pcm(26460);
  Random r{uint32_t(837427 + slot)};
  double low = 0, prev = 0;
  for (int i = 0; i < int(pcm.size()); ++i) {
    double t = i / 44100., n = r.next(), x;
    low += .43 * (n - low);
    switch (slot) {
    case 0:
      x = .41 * sin(tau * (51 * t + 3.2 * (1 - exp(-51 * t)))) * exp(-9 * t) +
          .09 * n * exp(-500 * t);
      break;
    case 1:
      x = .24 * sin(tau * (185 * t + .4 * (1 - exp(-70 * t)))) * exp(-25 * t) +
          .33 * (n - .65 * low) * exp(-16 * t);
      break;
    case 2:
      x = .50 * (low - prev) *
          (t < .036 ? exp(-180 * fmod(t, .012)) : exp(-19 * (t - .036)));
      break;
    default:
      x = .15 * (n - low) * exp(-42 * t);
    }
    prev += .12 * (low - prev);
    pcm[i] = x * min(1., (.6 - t) * 100);
  }
  return pcm;
}

struct Command {
  double bpm = 132;
  int division = 0, drum = 1;
  array<double, 8> v{0, .65, 0, .12, 0, 0, 0, .38};
  int hit = -1, kill = 0;
  double beatTime = 0;
  int bar = -1;
};
struct Voice {
  int slot;
  double position;
};

// Reset validity instead of clearing delay buffers in the callback.
struct Room {
  vector<vector<float>> lines;
  uint64_t age = 0;
  Room(double rate, initializer_list<double> delays) {
    for (auto t : delays)
      lines.emplace_back(lround(t * rate));
  }
  double feed(double input, double feedback) {
    double sum = 0;
    for (auto &line : lines) {
      auto &cell = line[age % line.size()];
      double past = age < line.size() ? 0 : cell;
      cell = input + feedback * past;
      sum += past;
    }
    ++age;
    return sum / lines.size();
  }
};

struct Spiral {
  vector<float> tape;
  size_t cursor = 0, valid = 0;
  double phase = 0, lag = 0, s1 = 0, s2 = 0;
  Random random{973272};
  explicit Spiral(double rate) : tape(ceil(.45 * rate)) {}
  void reset() {
    valid = 0;
    phase = lag = s1 = s2 = 0;
  }
  double tap(double delay) const {
    if (delay + 1 >= valid)
      return 0;
    double at = cursor + tape.size() - delay;
    auto idx = size_t(at);
    double frac = at - idx;
    return (1 - frac) * tape[idx % tape.size()] +
           frac * tape[(idx + 1) % tape.size()];
  }
  double process(double amount, double motion, double rate, double bpm) {
    if (amount < .00001) {
      reset();
      return 0;
    }
    double g =
        tan(M_PI * min(.32, 200 * exp2(4.7 * amount + 1.3 * motion) / rate));
    double damping = .58 - .39 * amount;
    double band = (s1 + g * (random.next() - s2)) / (1 + g * (g + damping));
    s2 += 2 * g * band;
    s1 = 2 * band - s1;
    double target = rate * 15 / bpm * (1 - .72 * amount);
    lag += lag ? (target - lag) * 24 / rate : target;
    double span = .052 * rate, b = phase < .5 ? phase + .5 : phase - .5;
    double u = .5 - .5 * cos(tau * phase), v = 1 - u;
    double echo =
        sqrt(.75 / (u * u + v * v)) *
        (u * tap(lag + (1 - phase) * span) + v * tap(lag + (1 - b) * span));
    phase += (exp2((2 + 7 * amount) / 12) - 1) / span;
    phase -= floor(phase);
    double dry = band * .65 * sqrt(damping / max(.025, g));
    tape[cursor] = tanh(dry + echo * (.42 + .38 * amount));
    cursor = (cursor + 1) % tape.size();
    valid = min(tape.size(), valid + 1);
    return (.58 * dry + .92 * echo) * min(1., 9 * amount) *
           (.55 + .45 * amount);
  }
};
} // namespace

struct Mixer {
  double rate;
  AudioUnit unit = nullptr;
  array<vector<float>, 4> kit;
  Voice voices[24]{};
  int count = 0;
  static constexpr unsigned capacity = 1024;
  Command queue[capacity], state;
  atomic<unsigned> read{0}, write{0};
  atomic<int> beat{0};
  atomic<uint64_t> rendered{0};
  array<double, 8> k = state.v;
  double phase = 0, pending = INFINITY, correction = 0, lfo = 0;
  int64_t last = -1;
  int barOffset = 0;
  Random white{1203981};
  double low = 0, slow = 0;
  Spiral spiral;
  Room drum, rooms[2];
  bool freshAudio = false;
  int live = 0, tail = -1, fade, release[2]{};

  explicit Mixer(double sr)
      : rate(sr), spiral(sr),
        drum(sr, {.0297, .0371, .0411, .0437, .0531, .0677}),
        rooms{{sr, {.0233, .0311, .0377, .0439}},
              {sr, {.0233, .0311, .0377, .0439}}},
        fade(int(lround(.085 * sr))) {
    for (int i = 0; i < 4; ++i)
      kit[i] = synth(i);
  }
  void strike(int slot) {
    freshAudio = true;
    if (count == 24) {
      for (int i = 1; i < count; ++i)
        voices[i - 1] = voices[i];
      --count;
    }
    voices[count++] = {slot, 0};
  }
  void update(const Command &c, double now) {
    if (c.division != state.division)
      pending = INFINITY;
    if (c.beatTime > 0 && now >= c.beatTime - .1 && now - c.beatTime < 2) {
      // Slew monotonically onto the closest grid. Never replay a crossing.
      double elapsed = (now - c.beatTime) * c.bpm / 60;
      auto anchor = llround(phase - elapsed);
      correction = anchor + elapsed - phase;
      if (c.bar >= 0)
        barOffset = (c.bar - int(anchor % 4) + 4) % 4;
      if (!count && !state.division) {
        phase += correction;
        if (phase < 0)
          phase += 4;
        last = int64_t(floor(phase * 8));
        correction = 0;
      }
    }
    if (c.kill) {
      bool fresh = false;
      for (int i = 0; i < 2; ++i) {
        if (k[i + 4] > .000001 && !release[i]) {
          release[i] = fade;
          fresh = true;
        }
      }
      if ((tail < 0 && freshAudio) || (tail >= fade && (fresh || freshAudio))) {
        freshAudio = false;
        live ^= 1;
        rooms[live].age = 0;
        tail = 0;
      }
    }
    state = c;
    if (c.hit >= 0)
      strike(c.hit);
  }
  double sample() {
    for (int i = 0; i < 8; ++i) {
      if ((i == 4 || i == 5) && release[i - 4])
        continue;
      k[i] += (state.v[i] - k[i]) * 180 / rate;
      if (abs(k[i] - state.v[i]) < 1e-9)
        k[i] = state.v[i];
    }
    auto grid = int64_t(floor(phase * 8));
    int d = state.division;
    if (grid != last) {
      if (d && grid % (8 / d) == 0)
        pending = grid / 8. + ((grid / (8 / d)) % 2) * state.v[2] / (3 * d);
      last = grid;
    }
    if (phase >= pending) {
      strike(state.drum);
      pending = INFINITY;
    }
    double delta = state.bpm / (60 * rate);
    double adj = clamp(correction * 12 / rate, -.18 * delta, .18 * delta);
    phase += delta + adj;
    correction -= adj;

    double drums = 0, step = 44100 / rate * exp2(k[0] / 12);
    int kept = 0;
    for (int j = 0; j < count; ++j) {
      auto v = voices[j];
      const auto &pcm = kit[v.slot];
      auto i = size_t(v.position);
      if (i >= pcm.size())
        continue;
      double next = i + 1 < pcm.size() ? pcm[i + 1] : 0;
      drums += 3.5 * (pcm[i] + (next - pcm[i]) * (v.position - i));
      v.position += step;
      voices[kept++] = v;
    }
    count = kept;
    double wet = drum.feed(drums, .73);
    lfo += delta * exp2(5 * k[6] - 2);
    lfo -= floor(lfo);
    double motion = k[6] > 0 ? sin(tau * lfo) * k[6] : 0;
    double hz =
        min(.35 * rate, 130 * exp2(6 * k[4] + motion * (1 + 3 * k[6] * k[6])));
    double a = 1 - exp(-tau * hz / rate);
    low += a * (white.next() - low);
    slow += .3 * a * (low - slow);
    double fx[2] = {(low - slow) * min(1., 9 * k[4]),
                    spiral.process(k[5], motion, rate, state.bpm)};
    for (int i = 0; i < 2; ++i)
      if (release[i]) {
        fx[i] *= .5 - .5 * cos(M_PI * (--release[i]) / fade);
        if (!release[i]) {
          k[i + 4] = 0;
          if (i)
            spiral.reset();
          else
            low = slow = 0;
        }
      }
    double mix = .82 * tanh((drums + wet * k[3]) * k[1] * .85 +
                            (fx[0] + fx[1]) * k[7] * (1 + .42 * motion));
    // Only new gestures may seed another tail. Decaying voices from the
    // previous release must not become audible on a later empty Kill.
    if ((k[4] > 0 && !release[0]) || (k[5] > 0 && !release[1]))
      freshAudio = true;
    rooms[live].feed(freshAudio ? mix : 0, .81);
    if (tail < 0)
      return mix;
    double room = rooms[1 - live].feed(tail < fade ? mix : 0, .81);
    double decay = 1 - tail / (1.65 * rate);
    double gain = .52 * min(1., tail / (.014 * rate)) * decay * decay;
    if (++tail >= 1.65 * rate)
      tail = -1;
    return clamp(mix + gain * room, -.82, .82);
  }
};

Mixer *mixCreate(double rate) { return new Mixer(rate); }
void mixDestroy(Mixer *m) {
  mixStop(m);
  delete m;
}
void mixSample(Mixer *m, int slot, const float *p, int n) {
  if (slot >= 0 && slot < 4 && n > 0)
    m->kit[slot].assign(p, p + n);
}
int mixSend(Mixer *m, double bpm, int d, int drum, const double *v, int hit,
            int kill, double time, int bar) {
  unsigned w = m->write.load(memory_order_relaxed),
           next = (w + 1) % Mixer::capacity;
  if (next == m->read.load(memory_order_acquire))
    return 0;
  auto &c = m->queue[w];
  c = {bpm, d, drum, {}, hit, kill, time, bar};
  copy_n(v, 8, c.v.begin());
  m->write.store(next, memory_order_release);
  return 1;
}
void mixRender(Mixer *m, float *out, int frames, double time) {
  unsigned r = m->read.load(memory_order_relaxed),
           stop = m->write.load(memory_order_acquire);
  while (r != stop) {
    m->update(m->queue[r], time);
    r = (r + 1) % Mixer::capacity;
  }
  m->read.store(r, memory_order_release);
  for (int i = 0; i < frames; ++i)
    out[i] = m->sample();
  m->beat.store((int64_t(m->phase) + m->barOffset) % 4, memory_order_relaxed);
  m->rendered.fetch_add(frames, memory_order_relaxed);
}
int mixBeat(Mixer *m) { return m->beat.load(memory_order_relaxed); }
uint64_t mixFrames(Mixer *m) { return m->rendered.load(memory_order_relaxed); }

static OSStatus output(void *ctx, AudioUnitRenderActionFlags *,
                       const AudioTimeStamp *ts, UInt32, UInt32 n,
                       AudioBufferList *buffers) {
  auto *mono = static_cast<float *>(buffers->mBuffers[0].mData);
  mixRender(static_cast<Mixer *>(ctx), mono, n,
            AudioConvertHostTimeToNanos(ts->mHostTime) * 1e-9);
  for (unsigned i = 1; i < buffers->mNumberBuffers; ++i)
    memcpy(buffers->mBuffers[i].mData, mono, n * sizeof(float));
  return noErr;
}
int mixStart(Mixer *m, uint32_t device) {
  AudioComponentDescription desc{kAudioUnitType_Output,
                                 kAudioUnitSubType_HALOutput,
                                 kAudioUnitManufacturer_Apple, 0, 0};
  auto component = AudioComponentFindNext(nullptr, &desc);
  if (!component)
    return -1;
  auto &unit = m->unit;
  OSStatus err = AudioComponentInstanceNew(component, &unit);
  if (err)
    return err;
  AudioStreamBasicDescription format{m->rate,
                                     kAudioFormatLinearPCM,
                                     kAudioFormatFlagsNativeFloatPacked |
                                         kAudioFormatFlagIsNonInterleaved,
                                     4,
                                     1,
                                     4,
                                     2,
                                     32,
                                     0};
  AURenderCallbackStruct cb{output, m};
  err =
      AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                           kAudioUnitScope_Global, 0, &device, sizeof(device));
  if (!err)
    err =
        AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat,
                             kAudioUnitScope_Input, 0, &format, sizeof(format));
  if (!err)
    err = AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback,
                               kAudioUnitScope_Input, 0, &cb, sizeof(cb));
  if (!err)
    err = AudioUnitInitialize(unit);
  if (!err)
    err = AudioOutputUnitStart(unit);
  if (err)
    mixStop(m);
  return err;
}
void mixStop(Mixer *m) {
  if (!m->unit)
    return;
  AudioOutputUnitStop(m->unit);
  AudioUnitUninitialize(m->unit);
  AudioComponentInstanceDispose(m->unit);
  m->unit = nullptr;
}
