#include "tape.h"
#include <SDL3/SDL.h>

static const char *const names[] = {"A", "B", "SELECT", "START", "RIGHT", "LEFT", "UP", "DOWN", "R", "L"};

static bool parse(char *word, int *keys) {
  *keys = 0;
  if (!SDL_strcmp(word, "-")) return true;
  char *rest = NULL;
  for (char *name = SDL_strtok_r(word, "+", &rest); name; name = SDL_strtok_r(NULL, "+", &rest)) {
    int i = 0;
    while (i < 10 && SDL_strcasecmp(name, names[i])) i++;
    if (i == 10) return false;
    *keys |= 1 << i;
  }
  return true;
}

bool tapeLoad(Tape *tape, const char *path) {
  char *text = SDL_LoadFile(path, NULL);
  if (!text) return false;
  bool good = true;
  char *rest = NULL;
  for (char *line = SDL_strtok_r(text, "\r\n", &rest); line && good; line = SDL_strtok_r(NULL, "\r\n", &rest)) {
    char word[128];
    TapeStep step;
    while (*line == ' ' || *line == '\t') line++;
    if (!*line || *line == '#') continue;
    good = SDL_sscanf(line, "%d %127s", &step.frame, word) == 2 && parse(word, &step.keys)
      && (!tape->count || step.frame >= tape->steps[tape->count - 1].frame);
    if (!good) { SDL_Log("Bad tape line: %s", line); break; }
    tape->steps = SDL_realloc(tape->steps, (tape->count + 1) * sizeof step);
    tape->steps[tape->count++] = step;
  }
  SDL_free(text);
  return good;
}

int tapeKeys(const Tape *tape, int frame) {
  int keys = 0;
  for (int i = 0; i < tape->count && tape->steps[i].frame <= frame; i++) keys = tape->steps[i].keys;
  return keys;
}
