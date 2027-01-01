// The game's own emulator bridge, compiled unchanged, plus what a desktop
// player needs to see of it. This is the one unit that includes the driver.
#include "GameDriver.h"
#include "core.h"

unsigned classicAudioLevel(void) {
  return atomic_load_explicit(&produced, memory_order_acquire) - atomic_load_explicit(&consumed, memory_order_acquire);
}
bool classicRunning(void) { return core != NULL; }
size_t classicStateSize(void) { return core ? core->stateSize(core) : 0; }
