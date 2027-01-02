#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum { PathMax = 1024 };
// %LOCALAPPDATA%/SuperdreamPort, or the directory in SD_DATA.
const char *dataFolder(void);
// Joins below the data folder and creates missing parent folders.
void dataPath(char out[PathMax], const char *format, ...);
bool fileExists(const char *path);
// Seconds since 1601, or -1 if there is no file.
double fileTime(const char *path);
// Writes beside the target, flushes, then replaces it in one step.
bool replaceFile(const char *path, const void *data, size_t size);
// Reads a file that the emulator holds open for writing. Free with SDL_free.
void *readShared(const char *path, size_t *size);
bool copyNew(const char *from, const char *to);
// Keeps the last ten distinct copies of a battery save.
void backupSave(const char *save, const char *key);
bool sha1(const void *data, size_t size, char hex[41]);
bool sha256(const void *data, size_t size, char hex[65]);
