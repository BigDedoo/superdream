#define WIN32_LEAN_AND_MEAN
#include "CartridgeNative.h"
#include <windows.h>
#include <errno.h>
#include <fcntl.h>
#include <io.h>
#include <stdlib.h>
#include <wchar.h>

static int fail(DWORD error) {
  switch (error) {
    case ERROR_FILE_NOT_FOUND: case ERROR_PATH_NOT_FOUND: case ERROR_INVALID_NAME: case ERROR_BAD_PATHNAME: errno = ENOENT; break;
    case ERROR_ACCESS_DENIED: case ERROR_SHARING_VIOLATION: case ERROR_LOCK_VIOLATION: errno = EACCES; break;
    case ERROR_FILE_EXISTS: case ERROR_ALREADY_EXISTS: errno = EEXIST; break;
    case ERROR_DISK_FULL: case ERROR_HANDLE_DISK_FULL: errno = ENOSPC; break;
    case ERROR_NOT_SAME_DEVICE: errno = EXDEV; break;
    case ERROR_TOO_MANY_OPEN_FILES: errno = EMFILE; break;
    default: errno = EIO;
  }
  return -1;
}

// Absolute, with backslashes, and with the long-path prefix where it is needed.
static wchar_t *wide(const char *path) {
  if (path[0] == '/' && path[1] && path[2] == ':') path++;  // the path of a file URL
  int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
  if (!n) { errno = EINVAL; return NULL; }
  wchar_t *raw = malloc(n * sizeof *raw);
  if (!raw) return NULL;
  MultiByteToWideChar(CP_UTF8, 0, path, -1, raw, n);
  DWORD need = GetFullPathNameW(raw, 0, NULL, NULL);
  wchar_t *full = need ? malloc((need + 8) * sizeof *full) : NULL;
  if (!full) { free(raw); errno = EINVAL; return NULL; }
  DWORD got = GetFullPathNameW(raw, need, full, NULL);
  free(raw);
  if (got >= MAX_PATH - 12 && wcsncmp(full, L"\\\\", 2)) {
    wmemmove(full + 4, full, got + 1);
    wmemcpy(full, L"\\\\?\\", 4);
  }
  return full;
}

static int is_link(const FILE_ATTRIBUTE_TAG_INFO *tag) {
  return (tag->FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)
    && (tag->ReparseTag == IO_REPARSE_TAG_SYMLINK || tag->ReparseTag == IO_REPARSE_TAG_MOUNT_POINT);
}

int sdc_hstat(void *handle, sdc_node *out) {
  BY_HANDLE_FILE_INFORMATION info;
  FILE_BASIC_INFO basic;
  FILE_ATTRIBUTE_TAG_INFO tag = {0};
  if (!handle || handle == INVALID_HANDLE_VALUE) { errno = EBADF; return -1; }
  if (!GetFileInformationByHandle(handle, &info) || !GetFileInformationByHandleEx(handle, FileBasicInfo, &basic, sizeof basic))
    return fail(GetLastError());
  GetFileInformationByHandleEx(handle, FileAttributeTagInfo, &tag, sizeof tag);  // FAT has none
  const int64_t epoch = 116444736000000000LL;
  out->size = (int64_t)info.nFileSizeHigh << 32 | info.nFileSizeLow;
  out->device = info.dwVolumeSerialNumber;
  out->identity = (uint64_t)info.nFileIndexHigh << 32 | info.nFileIndexLow;
  out->modified = basic.LastWriteTime.QuadPart - epoch;
  out->changed = (basic.ChangeTime.QuadPart ? basic.ChangeTime.QuadPart : basic.LastWriteTime.QuadPart) - epoch;
  out->links = info.nNumberOfLinks;
  int directory = info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY;
  out->mode = is_link(&tag) ? 0120777 : directory ? 0040700 : 0100600;
  if (directory) out->size = 0;
  return 0;
}

static HANDLE metadata(const wchar_t *path, DWORD flags) {
  return CreateFileW(path, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                     OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | flags, NULL);
}

static int lstat_wide(const wchar_t *path, sdc_node *out) {
  HANDLE h = metadata(path, FILE_FLAG_OPEN_REPARSE_POINT);
  if (h == INVALID_HANDLE_VALUE) return fail(GetLastError());
  int r = sdc_hstat(h, out);
  CloseHandle(h);
  return r;
}

int sdc_lstat(const char *path, sdc_node *out) {
  wchar_t *w = wide(path);
  if (!w) return -1;
  int r = lstat_wide(w, out);
  free(w);
  return r;
}

// A link anywhere above the last component. The last one is checked on the open handle.
static int linked_parent(wchar_t *path) {
  wchar_t *start = wcsncmp(path, L"\\\\?\\", 4) ? path : path + 4;
  for (wchar_t *c = wcslen(start) > 3 ? start + 3 : start; *c; c++) {
    if (*c != L'\\') continue;
    *c = 0;
    sdc_node node;
    int r = lstat_wide(path, &node);
    *c = L'\\';
    if (!r && (node.mode & 0170000) == 0120000) return 1;
  }
  return 0;
}

int sdc_open(const char *path, int flags) {
  wchar_t *w = wide(path);
  if (!w) return -1;
  if ((flags & SDC_NOFOLLOW_ANY) && linked_parent(w)) { free(w); errno = ELOOP; return -1; }
  int mode = flags & (_O_RDONLY | _O_WRONLY | _O_RDWR);
  DWORD access = mode == _O_RDONLY ? GENERIC_READ : mode == _O_WRONLY ? GENERIC_WRITE | FILE_READ_ATTRIBUTES : GENERIC_READ | GENERIC_WRITE;
  DWORD create = flags & _O_CREAT ? flags & _O_EXCL ? CREATE_NEW : flags & _O_TRUNC ? CREATE_ALWAYS : OPEN_ALWAYS
                                  : flags & _O_TRUNC ? TRUNCATE_EXISTING : OPEN_EXISTING;
  int check = flags & (SDC_NOFOLLOW | SDC_NOFOLLOW_ANY);
  HANDLE h = CreateFileW(w, access, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, create,
                         FILE_ATTRIBUTE_NORMAL | (check ? FILE_FLAG_OPEN_REPARSE_POINT : 0), NULL);
  free(w);
  if (h == INVALID_HANDLE_VALUE) return fail(GetLastError());
  sdc_node node;
  if (check && !sdc_hstat(h, &node) && (node.mode & 0170000) == 0120000) { CloseHandle(h); errno = ELOOP; return -1; }
  int fd = _open_osfhandle((intptr_t)h, _O_BINARY | _O_NOINHERIT | (mode == _O_RDONLY ? _O_RDONLY : 0));
  if (fd < 0) { CloseHandle(h); errno = EMFILE; }
  return fd;
}

int sdc_rename(const char *from, const char *to, int exclusive) {
  wchar_t *a = wide(from), *b = a ? wide(to) : NULL;
  int r = -1;
  if (a && b) r = MoveFileExW(a, b, MOVEFILE_WRITE_THROUGH | (exclusive ? 0 : MOVEFILE_REPLACE_EXISTING)) ? 0 : fail(GetLastError());
  free(a); free(b);
  return r;
}

int sdc_unlink(const char *path) {
  wchar_t *w = wide(path);
  if (!w) return -1;
  int r = DeleteFileW(w) ? 0 : fail(GetLastError());
  free(w);
  return r;
}

char *sdc_realpath(const char *path) {
  wchar_t *w = wide(path);
  if (!w) return NULL;
  HANDLE h = metadata(w, 0);
  free(w);
  if (h == INVALID_HANDLE_VALUE) { fail(GetLastError()); return NULL; }
  DWORD need = GetFinalPathNameByHandleW(h, NULL, 0, FILE_NAME_NORMALIZED);
  wchar_t *full = need ? malloc((need + 1) * sizeof *full) : NULL;
  DWORD got = full ? GetFinalPathNameByHandleW(h, full, need + 1, FILE_NAME_NORMALIZED) : 0;
  CloseHandle(h);
  if (!got) { free(full); errno = EIO; return NULL; }
  wchar_t *start = full;
  if (!wcsncmp(full, L"\\\\?\\UNC\\", 8)) { start = full + 6; start[0] = L'\\'; }
  else if (!wcsncmp(full, L"\\\\?\\", 4)) start = full + 4;
  for (wchar_t *c = start; *c; c++) if (*c == L'\\') *c = L'/';
  int n = WideCharToMultiByte(CP_UTF8, 0, start, -1, NULL, 0, NULL, NULL);
  char *out = malloc(n);
  if (out) WideCharToMultiByte(CP_UTF8, 0, start, -1, out, n, NULL, NULL);
  free(full);
  return out;
}
