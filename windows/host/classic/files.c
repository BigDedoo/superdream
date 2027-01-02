#include "files.h"
#include <SDL3/SDL.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>
#include <bcrypt.h>

static wchar_t *wide(const char *path, wchar_t out[PathMax]) {
  if (!MultiByteToWideChar(CP_UTF8, 0, path, -1, out, PathMax)) out[0] = 0;
  return out;
}

const char *dataFolder(void) {
  static char folder[PathMax];
  if (folder[0]) return folder;
  const char *custom = SDL_getenv("SD_DATA");
  wchar_t w[PathMax];
  if (custom && custom[0]) {
    SDL_strlcpy(folder, custom, sizeof folder);
  } else {
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", w, PathMax);
    char base[PathMax] = ".";
    if (n && n < PathMax) WideCharToMultiByte(CP_UTF8, 0, w, -1, base, sizeof base, NULL, NULL);
    SDL_snprintf(folder, sizeof folder, "%s/SuperdreamPort", base);
  }
  for (char *c = folder; *c; c++) if (*c == '\\') *c = '/';
  SDL_CreateDirectory(folder);
  return folder;
}

void dataPath(char out[PathMax], const char *format, ...) {
  char tail[PathMax];
  va_list args;
  va_start(args, format);
  SDL_vsnprintf(tail, sizeof tail, format, args);
  va_end(args);
  SDL_snprintf(out, PathMax, "%s/%s", dataFolder(), tail);
  char *last = strrchr(out, '/');
  *last = 0;
  SDL_CreateDirectory(out);
  *last = '/';
}

static bool attributes(const char *path, WIN32_FILE_ATTRIBUTE_DATA *info) {
  wchar_t w[PathMax];
  return GetFileAttributesExW(wide(path, w), GetFileExInfoStandard, info)
    && !(info->dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY);
}

bool fileExists(const char *path) {
  WIN32_FILE_ATTRIBUTE_DATA info;
  return attributes(path, &info);
}

double fileTime(const char *path) {
  WIN32_FILE_ATTRIBUTE_DATA info;
  if (!attributes(path, &info)) return -1;
  return (((uint64_t)info.ftLastWriteTime.dwHighDateTime << 32) | info.ftLastWriteTime.dwLowDateTime) / 1e7;
}

bool replaceFile(const char *path, const void *data, size_t size) {
  char temporary[PathMax];
  SDL_snprintf(temporary, sizeof temporary, "%s.new", path);
  wchar_t a[PathMax], b[PathMax];
  HANDLE file = CreateFileW(wide(temporary, a), GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
  if (file == INVALID_HANDLE_VALUE) return false;
  DWORD written = 0;
  bool good = size <= MAXDWORD && WriteFile(file, data, (DWORD)size, &written, NULL) && written == size && FlushFileBuffers(file);
  CloseHandle(file);
  if (good && MoveFileExW(a, wide(path, b), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) return true;
  DeleteFileW(a);
  return false;
}

void *readShared(const char *path, size_t *size) {
  wchar_t w[PathMax];
  HANDLE file = CreateFileW(wide(path, w), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
  if (file == INVALID_HANDLE_VALUE) return NULL;
  LARGE_INTEGER length;
  DWORD got = 0;
  void *data = GetFileSizeEx(file, &length) && length.QuadPart < 1 << 26 ? SDL_malloc((size_t)length.QuadPart + 1) : NULL;
  if (data && (!ReadFile(file, data, (DWORD)length.QuadPart, &got, NULL) || got != length.QuadPart)) {
    SDL_free(data);
    data = NULL;
  }
  CloseHandle(file);
  *size = got;
  return data;
}

bool copyNew(const char *from, const char *to) {
  wchar_t a[PathMax], b[PathMax];
  return CopyFileW(wide(from, a), wide(to, b), TRUE);
}

static int SDLCALL descending(const void *a, const void *b) {
  return strcmp(*(char *const *)b, *(char *const *)a);
}

void backupSave(const char *save, const char *key) {
  size_t size = 0;
  void *now = SDL_LoadFile(save, &size);
  if (!now || !size) { SDL_free(now); return; }
  char folder[PathMax], path[PathMax];
  dataPath(path, "SaveBackups/%s/x", key);
  SDL_strlcpy(folder, path, sizeof folder);
  *strrchr(folder, '/') = 0;
  int count = 0;
  char **names = SDL_GlobDirectory(folder, "*.sav", 0, &count);
  if (names) SDL_qsort(names, count, sizeof *names, descending);
  bool same = false;
  if (count) {
    size_t oldSize = 0;
    SDL_snprintf(path, sizeof path, "%s/%s", folder, names[0]);
    void *old = SDL_LoadFile(path, &oldSize);
    same = old && oldSize == size && !memcmp(old, now, size);
    SDL_free(old);
  }
  if (!same) {
    SYSTEMTIME t;
    GetLocalTime(&t);
    SDL_snprintf(path, sizeof path, "%s/%04d-%02d-%02d %02d-%02d-%02d-%03d.sav", folder, t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
    if (replaceFile(path, now, size)) {
      for (int i = 9; i < count; i++) {
        SDL_snprintf(path, sizeof path, "%s/%s", folder, names[i]);
        SDL_RemovePath(path);
      }
    }
  }
  SDL_free(names);
  SDL_free(now);
}

static bool digest(BCRYPT_ALG_HANDLE algorithm, const void *data, size_t size, char *hex, int length) {
  UCHAR hash[32];
  if (BCryptHash(algorithm, NULL, 0, (PUCHAR)data, (ULONG)size, hash, length)) return false;
  for (int i = 0; i < length; i++) SDL_snprintf(hex + 2 * i, 3, "%02x", hash[i]);
  return true;
}
bool sha1(const void *data, size_t size, char hex[41]) { return digest(BCRYPT_SHA1_ALG_HANDLE, data, size, hex, 20); }
bool sha256(const void *data, size_t size, char hex[65]) { return digest(BCRYPT_SHA256_ALG_HANDLE, data, size, hex, 32); }
