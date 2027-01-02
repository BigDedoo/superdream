// The Core Audio structures a render block sees, and a WASAPI output stream that pulls float PCM.
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
  uint32_t mNumberChannels;
  uint32_t mDataByteSize;
  void *_Nullable mData;
} AudioBuffer;

typedef struct {
  uint32_t mNumberBuffers;
  AudioBuffer mBuffers[1];  // in fact mNumberBuffers of them
} AudioBufferList;

typedef struct {
  int16_t mSubframes, mSubframeDivisor;
  uint32_t mCounter, mType, mFlags;
  int16_t mHours, mMinutes, mSeconds, mFrames;
} SMPTETime;

typedef struct {
  double mSampleTime;
  uint64_t mHostTime;  // ticks of QueryPerformanceCounter, or nanoseconds of CLOCK_MONOTONIC
  double mRateScalar;
  uint64_t mWordClockTime;
  SMPTETime mSMPTETime;
  uint32_t mFlags;  // 1: mSampleTime is valid, 2: mHostTime is valid
  uint32_t mReserved;
} AudioTimeStamp;

/// Fills interleaved samples. Called on a real-time thread, never concurrently.
typedef void (*sd_audio_render)(void *_Nonnull context, float *_Nonnull samples, uint32_t frames);

typedef struct {
  int32_t opened;        // how many times a device was opened
  int32_t playing;       // 1 while a device runs, 0 while waiting for one
  int32_t error;         // the last HRESULT that closed a device or kept it from opening
  uint32_t bufferFrames;
  double latency;        // seconds, as reported by the device
  uint64_t frames;       // pulled since the start
} sd_audio_status;

typedef struct sd_audio sd_audio;

/// Starts a thread that plays on the default device, and follows it when it changes, disappears or returns.
/// Having no device at the moment is not an error. Returns NULL, with an HRESULT, if Windows audio is unavailable.
sd_audio *_Nullable sd_audio_start(double rate, uint32_t channels, sd_audio_render _Nonnull render, void *_Nonnull context,
  int32_t *_Nonnull result);
/// Returns when the render callback can no longer run. Must not be called from it.
void sd_audio_stop(sd_audio *_Nonnull audio);
sd_audio_status sd_audio_state(sd_audio *_Nonnull audio);

#ifdef __cplusplus
}
#endif
