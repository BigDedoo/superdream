// Win32 side of superdream.exe: task dialogs, file dialogs, console and the classic player.
#include "HostNative.h"
#include "../classic/product.h"
#include <windows.h>
#include <commctrl.h>
#include <commdlg.h>
#include <shobjidl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>

static wchar_t *wide(const char *text) {
  if (!text) return NULL;
  int n = MultiByteToWideChar(CP_UTF8, 0, text, -1, NULL, 0);
  wchar_t *out = malloc((n + 1) * sizeof *out);
  MultiByteToWideChar(CP_UTF8, 0, text, -1, out, n);
  return out;
}

int hostAsk(const char *heading, const char *text, int icon, const char *const *buttons, int count) {
  TASKDIALOG_BUTTON list[8];
  count = count < 8 ? count : 8;
  bool links = false;
  for (int i = 0; i < count; i++) {
    list[i] = (TASKDIALOG_BUTTON){100 + i, wide(buttons[i])};
    links |= wcschr(list[i].pszButtonText, L'\n') != NULL;
  }
  wchar_t *h = wide(heading), *t = wide(text), *name = wide(productName());
  TASKDIALOGCONFIG c = {
    .cbSize = sizeof c, .hwndParent = hostHandle(), .hInstance = hostInstance(), .pszWindowTitle = name,
    .dwFlags = TDF_ALLOW_DIALOG_CANCELLATION | TDF_POSITION_RELATIVE_TO_WINDOW | (links ? TDF_USE_COMMAND_LINKS : 0),
    .pszMainInstruction = h, .pszContent = t, .cButtons = count, .pButtons = list,
    .pszMainIcon = icon == HostError ? TD_ERROR_ICON : icon == HostWarning ? TD_WARNING_ICON : icon == HostShield ? TD_SHIELD_ICON : NULL};
  int pressed = 0;
  HRESULT r = TaskDialogIndirect(&c, &pressed, NULL, NULL);
  if (FAILED(r)) MessageBoxW(c.hwndParent, t, h, MB_OK);
  free(name);
  for (int i = 0; i < count; i++) free((void *)list[i].pszButtonText);
  free(h); free(t);
  return pressed >= 100 ? pressed - 100 : -1;
}

typedef struct { HostPoll poll; void *context; bool marquee, done; } Progress;

static HRESULT CALLBACK progressing(HWND h, UINT message, WPARAM w, LPARAM l, LONG_PTR data) {
  Progress *p = (Progress *)data;
  if (message == TDN_CREATED) {
    SendMessageW(h, TDM_SET_MARQUEE_PROGRESS_BAR, TRUE, 0);
    SendMessageW(h, TDM_SET_PROGRESS_BAR_MARQUEE, TRUE, 0);
    SendMessageW(h, TDM_SET_PROGRESS_BAR_RANGE, 0, MAKELPARAM(0, 1000));
    p->marquee = true;
  } else if (message == TDN_TIMER) {
    int permille = -1;
    char text[256] = "";
    p->done = p->poll(p->context, &permille, text, sizeof text);
    if ((permille < 0) != p->marquee) {
      p->marquee = permille < 0;
      SendMessageW(h, TDM_SET_MARQUEE_PROGRESS_BAR, p->marquee, 0);
      if (p->marquee) SendMessageW(h, TDM_SET_PROGRESS_BAR_MARQUEE, TRUE, 0);
    }
    if (permille >= 0) SendMessageW(h, TDM_SET_PROGRESS_BAR_POS, permille, 0);
    wchar_t *t = wide(text);
    SendMessageW(h, TDM_SET_ELEMENT_TEXT, TDE_CONTENT, (LPARAM)t);
    free(t);
    if (p->done) SendMessageW(h, TDM_CLICK_BUTTON, IDCANCEL, 0);
  }
  return S_OK;
}

bool hostProgress(const char *heading, HostPoll poll, void *context) {
  Progress p = {poll, context};
  wchar_t *h = wide(heading), *name = wide(productName());
  TASKDIALOGCONFIG c = {
    .cbSize = sizeof c, .hwndParent = hostHandle(), .hInstance = hostInstance(), .pszWindowTitle = name,
    .dwFlags = TDF_SHOW_PROGRESS_BAR | TDF_CALLBACK_TIMER | TDF_ALLOW_DIALOG_CANCELLATION | TDF_CAN_BE_MINIMIZED, .dwCommonButtons = TDCBF_CANCEL_BUTTON,
    .pszMainInstruction = h, .pszContent = L" \n ", .pfCallback = progressing, .lpCallbackData = (LONG_PTR)&p};
  HRESULT r = TaskDialogIndirect(&c, NULL, NULL, NULL);
  if (FAILED(r)) {  // Never leave the work unobserved.
    int permille;
    char text[256];
    while (!(p.done = poll(context, &permille, text, sizeof text))) Sleep(100);
  }
  free(name);
  free(h);
  return p.done;
}

static char *narrow(const wchar_t *text) {
  int n = WideCharToMultiByte(CP_UTF8, 0, text, -1, NULL, 0, NULL, NULL);
  char *out = malloc(n + 1);
  WideCharToMultiByte(CP_UTF8, 0, text, -1, out, n, NULL, NULL);
  return out;
}

char *hostPick(int kind, const char *folder) {
  static const wchar_t *const filters[] = {
    L"Game Boy games\0*.gba;*.gbc;*.gb\0All files\0*.*\0", L"Graphics packs\0*.prismpack;*.dreampack\0All files\0*.*\0",
    L"Models\0*.glb;*.zip\0"};
  static const wchar_t *const titles[] = {L"Choose your game", L"Choose a graphics pack", L"Choose .glb models or a .zip file"};
  const DWORD size = kind == 2 ? 1 << 18 : 4096;  // room for thousands of names
  wchar_t *path = calloc(size, sizeof *path), *start = wide(folder);
  OPENFILENAMEW o = {
    .lStructSize = sizeof o, .hwndOwner = hostHandle(), .lpstrFile = path, .nMaxFile = size, .lpstrInitialDir = start,
    .lpstrFilter = filters[kind], .lpstrTitle = titles[kind],
    .Flags = OFN_FILEMUSTEXIST | OFN_HIDEREADONLY | OFN_NOCHANGEDIR | OFN_EXPLORER | (kind == 2 ? OFN_ALLOWMULTISELECT : 0)};
  char *out = NULL;
  if (GetOpenFileNameW(&o)) {
    // Several files arrive as the folder and the names, each ended by a zero.
    wchar_t *name = path + wcslen(path) + 1;
    if (kind != 2 || !*name) out = narrow(path);
    else {
      size_t count = 0, letters = 0, root = wcslen(path);
      for (wchar_t *n = name; *n; n += wcslen(n) + 1) { count++; letters += wcslen(n); }
      wchar_t *all = calloc(letters + count * (root + 2) + 1, sizeof *all), *end = all;
      for (wchar_t *n = name; *n; n += wcslen(n) + 1)
        end += swprintf(end, root + wcslen(n) + 3, L"%ls%ls%ls\n", path, path[root - 1] == L'\\' ? L"" : L"\\", n);
      out = narrow(all);
      free(all);
    }
  } else if (CommDlgExtendedError() == FNERR_BUFFERTOOSMALL) {
    hostAsk("Too many files", "Choose their folder instead.", HostWarning, (const char *const[]){"Close"}, 1);
  }
  free(path); free(start);
  return out;
}

char *hostPickFolder(const char *title) {
  char *out = NULL;
  bool mine = SUCCEEDED(CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE));
  IFileOpenDialog *d = NULL;
  if (SUCCEEDED(CoCreateInstance(&CLSID_FileOpenDialog, NULL, CLSCTX_INPROC_SERVER, &IID_IFileOpenDialog, (void **)&d))) {
    FILEOPENDIALOGOPTIONS options = 0;
    wchar_t *t = wide(title), *path = NULL;
    IShellItem *item = NULL;
    d->lpVtbl->GetOptions(d, &options);
    d->lpVtbl->SetOptions(d, options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR);
    d->lpVtbl->SetTitle(d, t);
    if (SUCCEEDED(d->lpVtbl->Show(d, hostHandle())) && SUCCEEDED(d->lpVtbl->GetResult(d, &item))) {
      if (SUCCEEDED(item->lpVtbl->GetDisplayName(item, SIGDN_FILESYSPATH, &path))) { out = narrow(path); CoTaskMemFree(path); }
      item->lpVtbl->Release(item);
    }
    free(t);
    d->lpVtbl->Release(d);
  }
  if (mine) CoUninitialize();
  return out;
}

enum { PromptText = 100, PromptEdit = 101 };
typedef struct { const char *title, *text, *accept; char *result; } Prompt;

static INT_PTR CALLBACK prompting(HWND h, UINT message, WPARAM w, LPARAM l) {
  Prompt *p = (Prompt *)GetWindowLongPtrW(h, DWLP_USER);
  if (message == WM_INITDIALOG) {
    p = (Prompt *)l;
    SetWindowLongPtrW(h, DWLP_USER, l);
    wchar_t *title = wide(p->title), *text = wide(p->text), *accept = wide(p->accept);
    SetWindowTextW(h, title);
    SetDlgItemTextW(h, PromptText, text);
    SetDlgItemTextW(h, IDOK, accept);
    SetDlgItemTextW(h, IDCANCEL, L"Cancel");
    free(title); free(text); free(accept);
    SendDlgItemMessageW(h, PromptEdit, EM_SETLIMITTEXT, 8000, 0);
    return TRUE;
  }
  if (message != WM_COMMAND || (LOWORD(w) != IDOK && LOWORD(w) != IDCANCEL)) return FALSE;
  if (LOWORD(w) == IDOK) {
    HWND edit = GetDlgItem(h, PromptEdit);
    int n = GetWindowTextLengthW(edit) + 1;
    wchar_t *text = calloc(n, sizeof *text);
    GetWindowTextW(edit, text, n);
    p->result = narrow(text);
    free(text);
  }
  EndDialog(h, LOWORD(w));
  return TRUE;
}

// A dialog template in memory. Each control starts on a multiple of four bytes.
static WORD *control(WORD *at, DWORD style, short x, short y, short width, short height, WORD id, WORD kind) {
  at = (WORD *)(((uintptr_t)at + 3) & ~(uintptr_t)3);
  *(DLGITEMTEMPLATE *)at = (DLGITEMTEMPLATE){style | WS_CHILD | WS_VISIBLE, 0, x, y, width, height, id};
  at += sizeof(DLGITEMTEMPLATE) / sizeof(WORD);
  *at++ = 0xFFFF; *at++ = kind;  // a predefined class
  *at++ = 0;  // no text
  *at++ = 0;  // no data
  return at;
}

char *hostPrompt(const char *title, const char *text, const char *accept) {
  _Alignas(4) WORD data[512] = {0};
  DLGTEMPLATE *d = (DLGTEMPLATE *)data;
  *d = (DLGTEMPLATE){DS_MODALFRAME | DS_SHELLFONT | DS_CENTER | WS_POPUP | WS_CAPTION | WS_SYSMENU, 0, 4, 0, 0, 300, 92};
  WORD *at = data + sizeof(DLGTEMPLATE) / sizeof(WORD);
  *at++ = 0; *at++ = 0; *at++ = 0;  // no menu, the standard class, no title yet
  *at++ = 9;
  const wchar_t font[] = L"Segoe UI";
  CopyMemory(at, font, sizeof font);
  at += sizeof font / sizeof(WORD);
  at = control(at, SS_LEFT, 8, 8, 284, 34, PromptText, 0x0082);
  at = control(at, WS_BORDER | WS_TABSTOP | ES_AUTOHSCROLL, 8, 46, 284, 14, PromptEdit, 0x0081);
  at = control(at, WS_TABSTOP | BS_DEFPUSHBUTTON, 168, 70, 60, 15, IDOK, 0x0080);
  at = control(at, WS_TABSTOP | BS_PUSHBUTTON, 232, 70, 60, 15, IDCANCEL, 0x0080);
  Prompt p = {title, text, accept, NULL};
  DialogBoxIndirectParamW(hostInstance(), d, hostHandle(), prompting, (LPARAM)&p);
  return p.result;
}

void hostAttachConsole(void) {
  // A program for the window subsystem has no console of its own. Redirected output already works.
  HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
  if ((out && out != INVALID_HANDLE_VALUE) || !AttachConsole(ATTACH_PARENT_PROCESS)) return;
  freopen("CONOUT$", "w", stdout);
  freopen("CONOUT$", "w", stderr);
}

bool hostClaim(const char *name) {
  wchar_t *n = wide(name);
  HANDLE h = CreateMutexW(NULL, TRUE, n);  // released when the program ends
  DWORD error = GetLastError();
  free(n);
  return !h || error != ERROR_ALREADY_EXISTS;
}

bool hostLaunch(const char *program, const char *argument) {
  wchar_t *p = wide(program), *a = wide(argument);
  size_t n = wcslen(p) + (a ? wcslen(a) : 0) + 8;
  wchar_t *line = malloc(n * sizeof *line);
  // Windows paths cannot contain quotes.
  swprintf(line, n, a ? L"\"%ls\" \"%ls\"" : L"\"%ls\"", p, a);
  STARTUPINFOW s = {.cb = sizeof s};
  PROCESS_INFORMATION i;
  BOOL good = CreateProcessW(p, line, NULL, NULL, FALSE, 0, NULL, NULL, &s, &i);
  if (good) {
    AllowSetForegroundWindow(i.dwProcessId);
    CloseHandle(i.hThread);
    CloseHandle(i.hProcess);
  }
  free(p); free(a); free(line);
  return good;
}
