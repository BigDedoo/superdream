#include "product.h"
#include <SDL3/SDL.h>
#include <string.h>

const char *productName(void) {
  static char name[64];
  if (name[0]) return name;
  SDL_strlcpy(name, "superdream", sizeof name);
  char path[4096];
  const char *base = SDL_GetBasePath();
  if (!base) return name;
  SDL_snprintf(path, sizeof path, "%sproduct.txt", base);
  size_t size = 0;
  char *text = SDL_LoadFile(path, &size);
  if (!text) return name;
  text[strcspn(text, "\r\n")] = 0;
  if (text[0] && SDL_strlen(text) < sizeof name) SDL_strlcpy(name, text, sizeof name);
  SDL_free(text);
  return name;
}
