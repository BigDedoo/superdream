// superdream-classic: the original picture, pixel for pixel.
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <windows.h>
#include "core.h"
#include "files.h"
#include "product.h"
#include "tape.h"

enum { KeyA = 1, KeyB = 2, KeySelect = 4, KeyStart = 8, KeyRight = 16, KeyLeft = 32, KeyUp = 64, KeyDown = 128, KeyR = 256, KeyL = 512 };
enum { Pads = 8, TargetLevel = 2200 };

static struct {
  SDL_Window *window;
  SDL_Renderer *renderer;
  SDL_Texture *texture;
  SDL_AudioStream *stream;
  SDL_Gamepad *pads[Pads];
  Uint32 opened;  // user event: a path chosen in the file dialog
  char rom[PathMax], key[41], title[256];
  int slot;
  double period, next;  // seconds
  double level;
  int frames;
  bool paused, focused, minimized, choosing, help, quit, fullscreen, turbo;
  char toast[160];
  double toastUntil;
  // Settings
  bool integer, pauseUnfocused, wasd;
  float volume;
  // Automation
  bool automatic, statistics;
  int limit;
  Tape tape;
  const char *picture;
  SDL_JoystickID virtualPad;
  SDL_Joystick *virtualStick;
  bool padTape, resume, suspend, resumed;
} app;

static SDL_AtomicInt underruns, pulls, audible;

static double now(void) { return SDL_GetTicksNS() / 1e9; }

static void toast(const char *format, ...) {
  va_list args;
  va_start(args, format);
  SDL_vsnprintf(app.toast, sizeof app.toast, format, args);
  va_end(args);
  app.toastUntil = now() + 2.5;
  SDL_Log("%s", app.toast);
}

// MARK: Settings

static void saveSettings(void) {
  if (app.automatic) return;
  char path[PathMax], text[PathMax + 256];
  dataPath(path, "classic.ini");
  int n = SDL_snprintf(text, sizeof text, "rom=%s\ninteger=%d\npause_unfocused=%d\nwasd=%d\nvolume=%.2f\nfullscreen=%d\n",
    app.rom, app.integer, app.pauseUnfocused, app.wasd, app.volume, app.fullscreen);
  replaceFile(path, text, n);
}

static void loadSettings(char recent[PathMax]) {
  app.integer = app.pauseUnfocused = app.wasd = true;
  app.volume = 1;
  recent[0] = 0;
  char path[PathMax];
  dataPath(path, "classic.ini");
  char *text = SDL_LoadFile(path, NULL), *rest = NULL;
  if (!text) return;
  for (char *line = SDL_strtok_r(text, "\r\n", &rest); line; line = SDL_strtok_r(NULL, "\r\n", &rest)) {
    char *value = SDL_strchr(line, '=');
    if (!value) continue;
    *value++ = 0;
    if (!strcmp(line, "rom")) SDL_strlcpy(recent, value, PathMax);
    else if (!strcmp(line, "integer")) app.integer = SDL_atoi(value);
    else if (!strcmp(line, "pause_unfocused")) app.pauseUnfocused = SDL_atoi(value);
    else if (!strcmp(line, "wasd")) app.wasd = SDL_atoi(value);
    else if (!strcmp(line, "volume")) app.volume = SDL_clamp((float)SDL_atof(value), 0, 1);
    else if (!strcmp(line, "fullscreen")) app.fullscreen = SDL_atoi(value);
  }
  SDL_free(text);
}

// MARK: Sound

// Device thread. Only drains PCM, as the iOS render block does, and ramps the
// gain so that pausing and resuming never click.
static void SDLCALL pull(void *user, SDL_AudioStream *stream, int needed, int total) {
  static float gain;
  float left[1024], right[1024], mixed[2048];
  const float target = SDL_GetAtomicInt(&audible) ? app.volume * app.volume : 0;
  for (int frames = needed / (int)(2 * sizeof(float)); frames > 0;) {
    int n = SDL_min(frames, 1024);
    if (target == 0 && gain < 1e-4f) {
      memset(mixed, 0, sizeof mixed);
      gain = 0;
    } else {
      if (target > 0 && SDL_GetAtomicInt(&pulls) && classicAudioLevel() < (unsigned)n) SDL_AddAtomicInt(&underruns, 1);
      if (target > 0 && classicAudioLevel() >= 1600) SDL_SetAtomicInt(&pulls, 1);
      gameAudio(left, right, n);
      for (int i = 0; i < n; i++) {
        gain += SDL_clamp(target - gain, -1 / 256.f, 1 / 256.f);
        mixed[2 * i] = left[i] * gain;
        mixed[2 * i + 1] = right[i] * gain;
      }
    }
    SDL_PutAudioStreamData(stream, mixed, n * 2 * sizeof(float));
    frames -= n;
  }
}

static void setAudible(bool on) {
  if (!on) SDL_SetAtomicInt(&pulls, 0);
  SDL_SetAtomicInt(&audible, on);
}

// The system clock paces the cartridge. The sound card has its own clock, so
// follow the queue with an inaudible change of rate (at most 0.5 %).
static void steerAudio(void) {
  if (!app.stream) return;
  app.level += (classicAudioLevel() - app.level) * 0.02;
  double error = (app.level - TargetLevel) / TargetLevel;
  SDL_SetAudioStreamFrequencyRatio(app.stream, (float)(1 + SDL_clamp(error * 0.02, -0.005, 0.005)));
}

// MARK: Cartridge

// The place at the last exit is a raw core state. It holds the game's memory but
// not the battery save, so a state from before an in-game save would make the
// game write its old progress over the new. A stamp beside the state therefore
// names both the state and the battery save it belongs to.
enum { StampSize = 129 };
static void resumePath(char path[PathMax]) { dataPath(path, "%s-v1.state", app.key); }
static void stampPath(char path[PathMax]) { dataPath(path, "%s-v1.state.sha256", app.key); }
static void batteryPath(char path[PathMax]) { dataPath(path, "%s.sav", app.key); }

static bool makeStamp(const void *state, size_t size, char stamp[StampSize + 1]) {
  char path[PathMax];
  batteryPath(path);
  size_t length = 0;
  void *battery = readShared(path, &length);
  // A missing battery counts as an empty one. An unreadable one proves nothing.
  bool good = (battery || !fileExists(path)) && sha256(state, size, stamp) && sha256(battery ? battery : "", length, stamp + 65);
  stamp[64] = ' ';
  SDL_free(battery);
  return good;
}

// Call before gameBoot, which can create or resize the battery.
static void *resumable(size_t *size) {
  char path[PathMax], save[PathMax], expected[StampSize + 1];
  resumePath(path);
  void *state = SDL_LoadFile(path, size);
  if (!state) return NULL;
  const double suspended = fileTime(path);
  stampPath(path);
  size_t length = 0;
  char *stamp = SDL_LoadFile(path, &length);
  batteryPath(save);
  // A state without a stamp comes from another program. Trust it only if it is the newer file.
  bool good = stamp ? length == StampSize && makeStamp(state, *size, expected) && !memcmp(stamp, expected, StampSize)
    : !fileExists(path) && fileTime(save) <= suspended;
  SDL_free(stamp);
  if (good) return state;
  SDL_free(state);
  toast("Started from your in-game save");
  return NULL;
}

static bool writeState(const char *path) {
  size_t size = classicStateSize();
  void *data = size ? SDL_malloc(size) : NULL;
  bool good = data && gameSave(data) && replaceFile(path, data, size);
  SDL_free(data);
  return good;
}

static bool readState(const char *path) {
  size_t size = 0;
  void *data = SDL_LoadFile(path, &size);
  bool good = data && gameRestore(data, size);
  SDL_free(data);
  return good;
}

static bool suspend(void) {
  if (!classicRunning()) return true;
  char path[PathMax], stamp[StampSize + 1];
  size_t size = classicStateSize();
  void *data = size ? SDL_malloc(size) : NULL;
  // If only one of the two files arrives, they do not match and the battery wins.
  bool good = data && gameSave(data) && makeStamp(data, size, stamp);
  stampPath(path);
  good = good && replaceFile(path, stamp, StampSize);
  resumePath(path);
  good = good && replaceFile(path, data, size);
  SDL_free(data);
  if (!good) toast("Could not save your place");
  return good;
}

static void closeGame(void) {
  if (!classicRunning()) return;
  suspend();
  if (app.stream) SDL_LockAudioStream(app.stream);
  gameClose();
  if (app.stream) SDL_UnlockAudioStream(app.stream);
  if (app.texture) SDL_DestroyTexture(app.texture);
  app.texture = NULL;
}

static void remember(void) {
  if (app.window) {
    char text[300];
    SDL_snprintf(text, sizeof text, "%s - %s classic", app.title, productName());
    SDL_SetWindowTitle(app.window, text);
  }
  saveSettings();
}

static bool boot(const char *rom, bool resume) {
  size_t size = 0;
  void *data = SDL_LoadFile(rom, &size);
  char key[41], save[PathMax];
  bool good = data && size >= 192 && size <= 33554432 && sha1(data, size, key) && gameRecognizes(rom);
  SDL_free(data);
  if (!good) {
    toast("Not a Game Boy, Color or Advance game");
    return false;
  }
  closeGame();
  SDL_strlcpy(app.key, key, sizeof app.key);
  if (rom != app.rom) SDL_strlcpy(app.rom, rom, sizeof app.rom);
  const char *name = app.rom;
  for (const char *c = app.rom; *c; c++) if (*c == '/' || *c == '\\') name = c + 1;
  SDL_strlcpy(app.title, name, sizeof app.title);
  char *dot = SDL_strrchr(app.title, '.');
  if (dot) *dot = 0;

  batteryPath(save);
  if (!fileExists(save)) {
    // Adopt a battery save from beside the ROM, without touching it.
    char beside[PathMax];
    SDL_strlcpy(beside, app.rom, sizeof beside);
    dot = SDL_strrchr(beside, '.');
    if (dot) SDL_strlcpy(dot, ".sav", sizeof beside - (dot - beside));
    if (dot && fileExists(beside) && copyNew(beside, save)) toast("Imported the save beside this ROM");
  }
  backupSave(save, key);
  size_t length = 0;
  void *place = resume ? resumable(&length) : NULL;
  app.resumed = false;
  if (app.stream) SDL_LockAudioStream(app.stream);
  setAudible(false);
  bool ready = gameBoot(app.rom, save);
  if (ready && place && !(app.resumed = gameRestore(place, length))) {
    // The core can change before it rejects a state, so start it again.
    toast("Could not resume, started from your in-game save");
    ready = gameBoot(app.rom, save);
  }
  if (app.stream) SDL_UnlockAudioStream(app.stream);
  SDL_free(place);
  if (!ready) {
    toast("The emulator could not start this game");
    return false;
  }
  app.period = 1 / gameRate();
  app.next = now();
  app.level = TargetLevel;
  app.frames = 0;
  app.paused = false;
  if (app.renderer) {
    app.texture = SDL_CreateTexture(app.renderer, SDL_PIXELFORMAT_XBGR8888, SDL_TEXTUREACCESS_STREAMING, gameWidth(), gameHeight());
    SDL_SetTextureBlendMode(app.texture, SDL_BLENDMODE_NONE);
  }
  remember();
  return true;
}

static void statePath(char path[PathMax], const char *name) { dataPath(path, "States/%s/%s.state", app.key, name); }

static void saveSlot(void) {
  char path[PathMax], name[16];
  SDL_snprintf(name, sizeof name, "slot%d", app.slot);
  statePath(path, name);
  toast(writeState(path) ? "Saved state %d" : "Could not save state %d", app.slot + 1);
}

static void loadSlot(bool undo) {
  char path[PathMax], safety[PathMax], name[16];
  SDL_snprintf(name, sizeof name, "slot%d", app.slot);
  statePath(path, undo ? "undo" : name);
  statePath(safety, "undo");
  if (!fileExists(path)) { toast(undo ? "Nothing to undo" : "State %d is empty", app.slot + 1); return; }
  if (!undo) writeState(safety);
  bool good = readState(path);
  if (!good && !undo) readState(safety);
  toast(!good ? "State %d is not valid" : undo ? "Load undone" : "Loaded state %d", app.slot + 1);
}

// MARK: Picture

static SDL_Surface *cartridgeSurface(void) {
  SDL_Surface *raw = SDL_CreateSurfaceFrom(gameWidth(), gameHeight(), SDL_PIXELFORMAT_XBGR8888, (void *)gameVideo(), gameWidth() * 4);
  SDL_Surface *picture = SDL_ConvertSurface(raw, SDL_PIXELFORMAT_RGB24);
  SDL_DestroySurface(raw);
  return picture;
}

static void screenshot(void) {
  if (!classicRunning()) return;
  char path[PathMax];
  SYSTEMTIME t;
  GetLocalTime(&t);
  dataPath(path, "Screenshots/%s %04d-%02d-%02d %02d-%02d-%02d-%03d.png", app.title, t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
  SDL_Surface *s = cartridgeSurface();
  toast(SDL_SavePNG(s, path) ? "Saved a screenshot" : "Could not save the screenshot");
  SDL_DestroySurface(s);
}

static void text(float x, float y, const char *s) {
  SDL_SetRenderDrawColor(app.renderer, 0, 0, 0, 255);
  SDL_RenderDebugText(app.renderer, x + 1, y + 1, s);
  SDL_SetRenderDrawColor(app.renderer, 255, 255, 255, 255);
  SDL_RenderDebugText(app.renderer, x, y, s);
}

static void draw(void) {
  int width, height;
  if (!SDL_GetCurrentRenderOutputSize(app.renderer, &width, &height) || width < 1 || height < 1) return;
  SDL_SetRenderScale(app.renderer, 1, 1);
  SDL_SetRenderDrawColor(app.renderer, 0, 0, 0, 255);
  SDL_RenderClear(app.renderer);
  if (app.texture) {
    const float w = (float)gameWidth(), h = (float)gameHeight();
    float scale = SDL_min(width / w, height / h);
    bool whole = app.integer && scale >= 1;
    if (whole) scale = floorf(scale);
    SDL_FRect box = {floorf((width - w * scale) / 2), floorf((height - h * scale) / 2), roundf(w * scale), roundf(h * scale)};
    SDL_UpdateTexture(app.texture, NULL, gameVideo(), gameWidth() * 4);
    SDL_SetTextureScaleMode(app.texture, whole || scale == floorf(scale) ? SDL_SCALEMODE_NEAREST : SDL_SCALEMODE_PIXELART);
    SDL_RenderTexture(app.renderer, app.texture, NULL, &box);
  }
  const float zoom = SDL_max(1.f, floorf(SDL_min(width / 360.f, height / 240.f)));
  const float right = width / zoom, bottom = height / zoom;
  SDL_SetRenderScale(app.renderer, zoom, zoom);
  static const char *const help[] = {
    "Arrows or WASD  D-pad", "X / K           A", "Z / J           B", "Q / E           L / R", "Enter           Start",
    "Backspace       Select", "", "F5 / F9         Save / load state", "F6 / F7         Previous / next state", "Shift+F9        Undo load",
    "Tab             Fast forward", "P               Pause", "- / =           Volume", "F8              Pause in background",
    "F10             Whole-pixel / full-height", "F11             Full screen", "F12             Screenshot", "Ctrl+O          Open a game",
    "Ctrl+R          Restart from save", "F2              A/S as L/R instead of WASD"};
  if (app.help || !app.texture) {
    float y = bottom / 2 - 10 * 5;
    if (app.help) {
      const int count = SDL_arraysize(help);
      SDL_SetRenderDrawBlendMode(app.renderer, SDL_BLENDMODE_BLEND);
      SDL_SetRenderDrawColor(app.renderer, 0, 0, 0, 200);
      SDL_RenderFillRect(app.renderer, NULL);
      for (int i = 0; i < count; i++) text(right / 2 - 170, bottom / 2 - count * 5.5f + i * 11, help[i]);
    } else {
      char title[80];
      SDL_snprintf(title, sizeof title, "%s classic", productName());
      const char *const lines[] = {title, "", "Drop a .gba, .gbc or .gb file here,", "or click to choose one.", "", "F1 shows the keys."};
      for (int i = 0; i < 6; i++, y += 12) text(right / 2 - SDL_strlen(lines[i]) * 4.f, y, lines[i]);
    }
  }
  if (app.texture && app.paused && !app.help) text(right / 2 - 24, bottom / 2 - 4, "Paused");
  if (now() < app.toastUntil) text(8, bottom - 16, app.toast);
  SDL_SetRenderScale(app.renderer, 1, 1);
}

// MARK: Input

static int padKeys(void) {
  int keys = 0;
  for (int i = 0; i < Pads; i++) {
    SDL_Gamepad *pad = app.pads[i];
    if (!pad) continue;
    // Follow the printed letters. Without letters, the right button is A, as on the console.
    for (int b = SDL_GAMEPAD_BUTTON_SOUTH; b <= SDL_GAMEPAD_BUTTON_NORTH; b++) {
      if (!SDL_GetGamepadButton(pad, b)) continue;
      switch (SDL_GetGamepadButtonLabel(pad, b)) {
        case SDL_GAMEPAD_BUTTON_LABEL_A: case SDL_GAMEPAD_BUTTON_LABEL_Y: case SDL_GAMEPAD_BUTTON_LABEL_CROSS: case SDL_GAMEPAD_BUTTON_LABEL_TRIANGLE:
          keys |= KeyA; break;
        default: keys |= KeyB;
      }
    }
#define MAP(button, key) if (SDL_GetGamepadButton(pad, SDL_GAMEPAD_BUTTON_##button)) keys |= key
    MAP(START, KeyStart); MAP(BACK, KeySelect);
    MAP(LEFT_SHOULDER, KeyL); MAP(RIGHT_SHOULDER, KeyR);
    MAP(DPAD_UP, KeyUp); MAP(DPAD_DOWN, KeyDown); MAP(DPAD_LEFT, KeyLeft); MAP(DPAD_RIGHT, KeyRight);
#undef MAP
    if (SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFT_TRIGGER) > 12000) keys |= KeyL;
    if (SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER) > 12000) keys |= KeyR;
    float x = SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTX) / 32767.f, y = SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTY) / 32767.f;
    if (x * x + y * y > 0.2f) {
      // Eight equal sectors: tan(22.5 degrees) separates straight from diagonal.
      if (fabsf(x) > 0.4142f * fabsf(y)) keys |= x > 0 ? KeyRight : KeyLeft;
      if (fabsf(y) > 0.4142f * fabsf(x)) keys |= y > 0 ? KeyDown : KeyUp;
    }
  }
  return keys;
}

static int keyboardKeys(void) {
  const bool *down = SDL_GetKeyboardState(NULL);
  if (SDL_GetModState() & (SDL_KMOD_CTRL | SDL_KMOD_ALT | SDL_KMOD_GUI)) return 0;
  int keys = 0;
#define MAP(code, key) if (down[SDL_SCANCODE_##code]) keys |= key
  MAP(X, KeyA); MAP(K, KeyA); MAP(Z, KeyB); MAP(J, KeyB);
  MAP(Q, KeyL); MAP(E, KeyR); MAP(RETURN, KeyStart); MAP(KP_ENTER, KeyStart); MAP(BACKSPACE, KeySelect); MAP(RSHIFT, KeySelect);
  MAP(UP, KeyUp); MAP(DOWN, KeyDown); MAP(LEFT, KeyLeft); MAP(RIGHT, KeyRight);
  if (app.wasd) {
    MAP(W, KeyUp); MAP(S, KeyDown); MAP(A, KeyLeft); MAP(D, KeyRight);
  } else {
    MAP(A, KeyL); MAP(S, KeyR);
  }
#undef MAP
  return keys;
}

static void driveVirtualPad(int keys) {
  static const int buttons[] = {SDL_GAMEPAD_BUTTON_SOUTH, SDL_GAMEPAD_BUTTON_EAST, SDL_GAMEPAD_BUTTON_BACK, SDL_GAMEPAD_BUTTON_START,
    SDL_GAMEPAD_BUTTON_DPAD_RIGHT, SDL_GAMEPAD_BUTTON_DPAD_LEFT, SDL_GAMEPAD_BUTTON_DPAD_UP, SDL_GAMEPAD_BUTTON_DPAD_DOWN,
    SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER, SDL_GAMEPAD_BUTTON_LEFT_SHOULDER};
  for (int i = 0; i < 10; i++) SDL_SetJoystickVirtualButton(app.virtualStick, buttons[i], keys >> i & 1);
  SDL_UpdateGamepads();
}

static int readKeys(void) {
  int keys;
  if (app.tape.count && !app.padTape) keys = tapeKeys(&app.tape, app.frames);
  else {
    if (app.padTape) driveVirtualPad(tapeKeys(&app.tape, app.frames));
    keys = (app.padTape ? 0 : keyboardKeys()) | padKeys();
  }
  // A real D-pad cannot press opposite sides, and some games break if it does.
  if ((keys & (KeyLeft | KeyRight)) == (KeyLeft | KeyRight)) keys &= ~(KeyLeft | KeyRight);
  if ((keys & (KeyUp | KeyDown)) == (KeyUp | KeyDown)) keys &= ~(KeyUp | KeyDown);
  return keys;
}

static void SDLCALL chosen(void *user, const char *const *files, int filter) {
  SDL_Event e = {.user = {.type = app.opened, .data1 = files && files[0] ? SDL_strdup(files[0]) : NULL}};
  SDL_PushEvent(&e);
}

static void choose(void) {
  static const SDL_DialogFileFilter filters[] = {{"Game Boy games", "gba;gbc;gb"}, {"All files", "*"}};
  if (app.choosing) return;
  app.choosing = true;
  SDL_ShowOpenFileDialog(chosen, NULL, app.window, filters, 2, NULL, false);
}

static void setFullscreen(bool on) {
  app.fullscreen = on;
  SDL_SetWindowFullscreen(app.window, on);
  on ? SDL_HideCursor() : SDL_ShowCursor();
  saveSettings();
}

static void setVolume(float v) {
  app.volume = SDL_clamp(roundf(v * 10) / 10, 0, 1);
  toast("Volume %d%%", (int)(app.volume * 100 + 0.5f));
  saveSettings();
}

static void shortcut(const SDL_KeyboardEvent *e) {
  if (e->repeat) return;
  const bool game = classicRunning(), control = e->mod & SDL_KMOD_CTRL;
  switch (e->key) {
    case SDLK_F1: app.help = !app.help; break;
    case SDLK_F2:
      app.wasd = !app.wasd;
      toast(app.wasd ? "WASD moves, Q/E are L/R" : "Arrows move, A/S or Q/E are L/R");
      saveSettings();
      break;
    case SDLK_F5: if (game) saveSlot(); break;
    case SDLK_F6: app.slot = (app.slot + 9) % 10; toast("State %d", app.slot + 1); break;
    case SDLK_F7: app.slot = (app.slot + 1) % 10; toast("State %d", app.slot + 1); break;
    case SDLK_F8:
      app.pauseUnfocused = !app.pauseUnfocused;
      SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, app.pauseUnfocused ? "0" : "1");
      toast(app.pauseUnfocused ? "Pauses in the background" : "Keeps running in the background");
      saveSettings();
      break;
    case SDLK_F9: if (game) loadSlot(e->mod & SDL_KMOD_SHIFT); break;
    case SDLK_F10: app.integer = !app.integer; toast(app.integer ? "Whole pixels" : "Full height"); saveSettings(); break;
    case SDLK_F11: setFullscreen(!app.fullscreen); break;
    case SDLK_F12: screenshot(); break;
    case SDLK_RETURN: if (e->mod & SDL_KMOD_ALT) setFullscreen(!app.fullscreen); break;
    case SDLK_ESCAPE: if (app.help) app.help = false; else if (app.fullscreen) setFullscreen(false); break;
    case SDLK_P: if (game) app.paused = !app.paused; break;
    case SDLK_MINUS: setVolume(app.volume - 0.1f); break;
    case SDLK_EQUALS: case SDLK_PLUS: setVolume(app.volume + 0.1f); break;
    case SDLK_O: if (control) choose(); break;
    case SDLK_R: if (control && game) { boot(app.rom, false); toast("Restarted from your save"); } break;
  }
}

static void handle(const SDL_Event *e) {
  if (e->type == app.opened) {
    app.choosing = false;
    if (e->user.data1) boot(e->user.data1, true);
    SDL_free(e->user.data1);
    return;
  }
  switch (e->type) {
    case SDL_EVENT_QUIT: case SDL_EVENT_TERMINATING: app.quit = true; break;
    case SDL_EVENT_KEY_DOWN: shortcut(&e->key); break;
    case SDL_EVENT_MOUSE_BUTTON_DOWN: if (!classicRunning()) choose(); break;
    case SDL_EVENT_DROP_FILE: boot(e->drop.data, true); SDL_RaiseWindow(app.window); break;
    case SDL_EVENT_WINDOW_FOCUS_GAINED: app.focused = true; break;
    case SDL_EVENT_WINDOW_FOCUS_LOST: app.focused = false; suspend(); break;
    case SDL_EVENT_WINDOW_MINIMIZED: app.minimized = true; break;
    case SDL_EVENT_WINDOW_RESTORED: case SDL_EVENT_WINDOW_MAXIMIZED: app.minimized = false; break;
    case SDL_EVENT_GAMEPAD_ADDED:
      for (int i = 0; i < Pads; i++) if (!app.pads[i]) {
        app.pads[i] = SDL_OpenGamepad(e->gdevice.which);
        if (app.pads[i]) toast("Connected %s", SDL_GetGamepadName(app.pads[i]));
        break;
      }
      break;
    case SDL_EVENT_GAMEPAD_REMOVED:
      for (int i = 0; i < Pads; i++) if (app.pads[i] && SDL_GetGamepadID(app.pads[i]) == e->gdevice.which) {
        SDL_CloseGamepad(app.pads[i]);
        app.pads[i] = NULL;
        toast("Controller disconnected");
        if (!app.automatic && classicRunning()) app.paused = true;
      }
      break;
  }
}

// MARK: Loop

static bool running(void) {
  if (!classicRunning() || app.paused || app.help || app.choosing) return false;
  return app.automatic || (!app.minimized && (app.focused || !app.pauseUnfocused));
}

// Steps whatever is due, then shows the newest frame. With vertical sync the
// present call blocks, so a display slower than the cartridge runs two steps.
static void advance(void) {
  double time = now();
  if (running()) {
    if (time - app.next > 8 * app.period) app.next = time;  // A long stall is not replayed.
    int due = 0;
    while (app.next <= time) { due++; app.next += app.period; }
    if (!due) return;
    if (app.turbo) due *= 4;
    for (int i = 0; i < due && (!app.limit || app.frames < app.limit); i++) {
      gameStep(readKeys());
      app.frames++;
    }
    setAudible(!app.turbo);
    steerAudio();
  } else {
    setAudible(false);
    app.next = time;
  }
  draw();
  SDL_RenderPresent(app.renderer);
}

// Windows runs its own loop while the user drags or resizes the window.
static bool SDLCALL watch(void *user, SDL_Event *e) {
  if (e->type == SDL_EVENT_WINDOW_EXPOSED && e->window.data1 == 1 && SDL_IsMainThread()) advance();
  return true;
}

static int headless(const char *rom, int scale) {
  if (!boot(rom, app.resume)) return 2;
  double start = now();
  float left[1024], right[1024];
  double energy = 0;
  for (; app.frames < app.limit; app.frames++) {
    gameStep(tapeKeys(&app.tape, app.frames));
    for (unsigned n; classicAudioLevel() >= 1600 && (n = SDL_min(classicAudioLevel(), 800u));) {
      gameAudio(left, right, n);
      for (unsigned i = 0; i < n; i++) energy += left[i] * left[i];
    }
  }
  printf("%s, frames %d, %dx%d at %.4f Hz, %.0fx real time, audio energy %.3f\n", app.resumed ? "resumed" : "started", app.frames, gameWidth(), gameHeight(), gameRate(),
    app.frames * app.period / (now() - start), energy);
  if (app.picture) {
    SDL_Surface *s = cartridgeSurface();
    SDL_Surface *large = SDL_ScaleSurface(s, s->w * scale, s->h * scale, SDL_SCALEMODE_NEAREST);
    if (!SDL_SavePNG(large, app.picture)) { printf("%s\n", SDL_GetError()); return 3; }
  }
  if (app.suspend && !suspend()) return 3;
  gameClose();
  return 0;
}

static void attachVirtualPad(void) {
  SDL_VirtualJoystickDesc d;
  SDL_INIT_INTERFACE(&d);
  d.type = SDL_JOYSTICK_TYPE_GAMEPAD;
  d.naxes = SDL_GAMEPAD_AXIS_COUNT;
  d.nbuttons = SDL_GAMEPAD_BUTTON_COUNT;
  d.vendor_id = 0x045e; d.product_id = 0x028e;
  d.name = "Test pad";
  app.virtualPad = SDL_AttachVirtualJoystick(&d);
  app.virtualStick = SDL_OpenJoystick(app.virtualPad);
  if (!app.virtualStick) SDL_Log("No virtual pad: %s", SDL_GetError());
}

static int play(const char *rom) {
  SDL_SetHint(SDL_HINT_AUDIO_DEVICE_SAMPLE_FRAMES, "480");
  SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, app.pauseUnfocused && !app.automatic ? "0" : "1");
  SDL_SetHint(SDL_HINT_WINDOWS_CLOSE_ON_ALT_F4, "1");
  char title[80];
  SDL_snprintf(title, sizeof title, "%s classic", productName());
  SDL_SetAppMetadata(title, "1.0", NULL);
  if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_GAMEPAD)) {
    SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, title, SDL_GetError(), NULL);
    return 1;
  }
  app.opened = SDL_RegisterEvents(1);
  app.focused = true;
  SDL_Rect screen = {0, 0, 1280, 800};
  SDL_GetDisplayUsableBounds(SDL_GetPrimaryDisplay(), &screen);
  int scale = SDL_max(2, SDL_min(screen.w * 3 / 4 / 240, screen.h * 3 / 4 / 160));
  app.window = SDL_CreateWindow(title, 240 * scale, 160 * scale, SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY | (app.fullscreen && !app.automatic ? SDL_WINDOW_FULLSCREEN : 0));
  app.renderer = app.window ? SDL_CreateRenderer(app.window, NULL) : NULL;
  if (!app.renderer) {
    SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, title, SDL_GetError(), NULL);
    return 1;
  }
  SDL_SetWindowMinimumSize(app.window, 240, 160);
  SDL_SetRenderVSync(app.renderer, 1);
  if (app.fullscreen && !app.automatic) SDL_HideCursor();
  const SDL_AudioSpec spec = {SDL_AUDIO_F32, 2, 48000};
  app.stream = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, pull, NULL);
  if (app.stream) SDL_ResumeAudioStreamDevice(app.stream);
  else toast("No sound: %s", SDL_GetError());
  if (rom[0]) boot(rom, !app.automatic);
  SDL_AddEventWatch(watch, NULL);

  double start = now(), worst = 0, previous = start;
  while (!app.quit) {
    // Wait first, then read input, so that each frame sees the latest keys.
    if (running()) {
      double wait = app.next - now();
      if (wait > 0) SDL_DelayPrecise((Uint64)(wait * 1e9));
    } else {
      SDL_WaitEventTimeout(NULL, now() < app.toastUntil ? 50 : 250);
    }
    for (SDL_Event e; SDL_PollEvent(&e);) handle(&e);
    app.turbo = !app.automatic && SDL_GetKeyboardState(NULL)[SDL_SCANCODE_TAB];
    if (app.padTape && app.frames >= 20 && !app.virtualStick) attachVirtualPad();
    advance();
    double t = now();
    if (app.frames > 60) worst = SDL_max(worst, t - previous);
    previous = t;
    if (app.limit && app.frames >= app.limit) app.quit = true;
  }
  if (app.statistics) {
    float refresh = 0;
    const SDL_DisplayMode *mode = SDL_GetCurrentDisplayMode(SDL_GetDisplayForWindow(app.window));
    if (mode) refresh = mode->refresh_rate;
    SDL_AudioSpec device = {0};
    if (app.stream) SDL_GetAudioDeviceFormat(SDL_GetAudioStreamDevice(app.stream), &device, NULL);
    printf("frames %d in %.3f s = %.3f Hz on a %.2f Hz display (%s), longest gap %.1f ms, audio underruns %d, queue %.0f samples, device %d Hz x%d\n",
      app.frames, now() - start, app.frames / (now() - start), refresh, SDL_GetRendererName(app.renderer), worst * 1000, SDL_GetAtomicInt(&underruns), app.level, device.freq, device.channels);
  }
  if (app.picture && classicRunning()) {
    draw();
    SDL_Surface *s = SDL_RenderReadPixels(app.renderer, NULL);
    if (!s || !SDL_SavePNG(s, app.picture)) printf("%s\n", SDL_GetError());
    SDL_DestroySurface(s);
  }
  setAudible(false);
  if (!app.automatic) closeGame();
  saveSettings();
  if (app.stream) SDL_DestroyAudioStream(app.stream);
  gameClose();
  SDL_Quit();
  return 0;
}

static const char usage[] =
  "superdream-classic [game.gba] [options]\n"
  "  --frames N        stop after N frames, without a window unless --windowed\n"
  "  --input TAPE      play a tape: lines of \"frame KEY+KEY\", or \"frame -\"\n"
  "  --screenshot PNG  save the last frame\n"
  "  --resume          with --frames, continue from the place kept at the last exit\n"
  "  --suspend         with --frames, keep the place at the end. Without it a run ends like a crash\n"
  "  --scale K         enlarge a headless screenshot\n"
  "  --windowed        run --frames in real time, in a window with sound\n"
  "  --pad             play the tape through a virtual gamepad that is plugged in late\n"
  "  --stats           print pacing and sound statistics\n"
  "  --aspect          fill the height instead of using whole pixels\n";

int main(int argc, char **argv) {
  if (AttachConsole(ATTACH_PARENT_PROCESS) && !GetStdHandle(STD_OUTPUT_HANDLE)) {
    freopen("CONOUT$", "w", stdout);
    freopen("CONOUT$", "w", stderr);
  }
  char recent[PathMax];
  loadSettings(recent);
  const char *rom = NULL;
  bool windowed = false;
  int scale = 1;
  for (int i = 1; i < argc; i++) {
    const char *a = argv[i], *value = i + 1 < argc ? argv[i + 1] : NULL;
    if (!strcmp(a, "--frames") && value) { app.limit = SDL_atoi(value); app.automatic = true; i++; }
    else if (!strcmp(a, "--input") && value) { if (!tapeLoad(&app.tape, value)) { printf("Cannot read tape %s\n", value); return 2; } i++; }
    else if (!strcmp(a, "--screenshot") && value) { app.picture = value; i++; }
    else if (!strcmp(a, "--resume")) app.resume = true;
    else if (!strcmp(a, "--suspend")) app.suspend = true;
    else if (!strcmp(a, "--scale") && value) { scale = SDL_clamp(SDL_atoi(value), 1, 16); i++; }
    else if (!strcmp(a, "--windowed")) windowed = true;
    else if (!strcmp(a, "--pad")) app.padTape = true;
    else if (!strcmp(a, "--stats")) app.statistics = true;
    else if (!strcmp(a, "--aspect")) app.integer = false;
    else if (!strcmp(a, "--help")) { printf("%s", usage); return 0; }
    else if (a[0] == '-') { printf("Unknown option %s\n%s", a, usage); return 2; }
    else rom = a;
  }
  if (app.limit && !windowed) {
    if (!rom) { printf("--frames needs a game\n"); return 2; }
    int result = headless(rom, scale);
    fflush(stdout);
    return result;
  }
  if (!rom && !fileExists(recent)) recent[0] = 0;
  return play(rom ? rom : recent);
}
