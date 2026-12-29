// Talfooz.exe, the single file that friends download.
// It holds the whole app. It unpacks it to %LOCALAPPDATA%\TalfoozApp\app once per version and starts it.
// The folder keeps the same name for every version, so a pinned taskbar icon survives updates.
#include <windows.h>
#include <setupapi.h>
#include <shlobj.h>

#include <cstdio>
#include <filesystem>
#include <fstream>
#include <string>

namespace fs = std::filesystem;

// VERSION ("0.1.0") and BUILD_ID (the package's checksum) come from tool/release.ps1.
static const std::string kRelease = VERSION " " BUILD_ID;

struct Message { std::wstring text; };

static UINT CALLBACK OnCabinet(PVOID context, UINT notice, UINT_PTR first, UINT_PTR) {
  if (notice == SPFILENOTIFY_FILEINCABINET) {
    auto info = reinterpret_cast<FILE_IN_CABINET_INFO_W*>(first);
    const fs::path target = *static_cast<fs::path*>(context) / info->NameInCabinet;
    std::error_code error;
    fs::create_directories(target.parent_path(), error);
    if (error || target.native().size() >= MAX_PATH) return FILEOP_ABORT;
    wcscpy_s(info->FullTargetName, target.c_str());
    return FILEOP_DOIT;
  }
  if (notice == SPFILENOTIFY_FILEEXTRACTED) {
    return reinterpret_cast<FILEPATHS_W*>(first)->Win32Error;
  }
  return notice == SPFILENOTIFY_NEEDNEWCABINET ? ERROR_INVALID_DATA : NO_ERROR;
}

static std::string InstalledRelease(const fs::path& app) {
  std::ifstream file(app / L"release.txt");
  std::string line;
  std::getline(file, line);
  return fs::exists(app / L"talfooz.exe") ? line : "";
}

static bool IsNewer(const std::string& a, const std::string& b) {
  int x[3] = {}, y[3] = {};
  if (sscanf_s(a.c_str(), "%d.%d.%d", &x[0], &x[1], &x[2]) != 3) return false;
  if (sscanf_s(b.c_str(), "%d.%d.%d", &y[0], &y[1], &y[2]) != 3) return true;
  for (int i = 0; i < 3; i++) if (x[i] != y[i]) return x[i] > y[i];
  return false;
}

static void Unpack(const fs::path& root, const fs::path& app) {
  const fs::path fresh = root / L"app.new", old = root / L"app.old", cab = root / L"app.cab";
  fs::remove_all(fresh);
  fs::remove_all(old);
  fs::create_directories(fresh);

  HRSRC found = FindResourceW(nullptr, L"PACKAGE", RT_RCDATA);
  HGLOBAL loaded = found ? LoadResource(nullptr, found) : nullptr;
  if (!loaded) throw Message{L"This file is damaged. Please download Talfooz again."};
  {
    std::ofstream out(cab, std::ios::binary);
    out.write(static_cast<const char*>(LockResource(loaded)), SizeofResource(nullptr, found));
    out.close();
    if (!out) throw Message{L"Talfooz could not be unpacked. Is the disk full?"};
  }
  fs::path target = fresh;
  const bool ok = SetupIterateCabinetW(cab.c_str(), 0, OnCabinet, &target);
  std::error_code ignored;
  fs::remove(cab, ignored);
  if (!ok) throw Message{L"Talfooz could not be unpacked. Is the disk full?"};
  std::ofstream(fresh / L"release.txt") << kRelease << "\n";

  // Windows refuses to rename the folder of a running app. After "Restart to finish
  // updating" the old app needs a moment to close, so try for a while.
  std::error_code error;
  if (fs::exists(app)) {
    for (int tries = 0; tries < 40; tries++) {
      fs::rename(app, old, error);
      if (!error) break;
      Sleep(200);
    }
    if (error) throw Message{L"Another version of Talfooz is open. Close it, then open this file again."};
  }
  fs::rename(fresh, app, error);
  if (error) {
    fs::rename(old, app, ignored);
    throw Message{L"Talfooz could not be updated. Please open this file again."};
  }
  fs::remove_all(old, ignored);
}

static HWND ShowWaiting(HINSTANCE instance) {
  const int width = 360, height = 90;
  HWND window = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW, L"STATIC",
      L"Preparing Talfooz. This happens once per version...",
      WS_POPUP | WS_BORDER | SS_CENTER | SS_CENTERIMAGE,
      (GetSystemMetrics(SM_CXSCREEN) - width) / 2, (GetSystemMetrics(SM_CYSCREEN) - height) / 2,
      width, height, nullptr, nullptr, instance, nullptr);
  SendMessageW(window, WM_SETFONT, reinterpret_cast<WPARAM>(GetStockObject(DEFAULT_GUI_FONT)), FALSE);
  ShowWindow(window, SW_SHOWNORMAL);
  UpdateWindow(window);
  return window;
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR arguments, int) {
  // Two quick double-clicks must not unpack at the same time.
  HANDLE once = CreateMutexW(nullptr, FALSE, L"Local\\TalfoozLauncher");
  if (once) WaitForSingleObject(once, INFINITE);
  try {
    PWSTR local = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local))) {
      throw Message{L"Windows did not say where to keep the app."};
    }
    const fs::path root = fs::path(local) / L"TalfoozApp", app = root / L"app";
    CoTaskMemFree(local);
    // Started by the app, this program would otherwise sit in the folder it must replace.
    fs::create_directories(root);
    SetCurrentDirectoryW(root.c_str());

    // An older download starts the newer app that is already there.
    const std::string installed = InstalledRelease(app);
    if (installed != kRelease && !IsNewer(installed, kRelease)) {
      // Closes before any error message, which it would otherwise cover.
      struct Waiting { HWND window; ~Waiting() { DestroyWindow(window); } } waiting{ShowWaiting(instance)};
      Unpack(root, app);
    }

    const fs::path exe = app / L"talfooz.exe";
    std::wstring command = L"\"" + exe.wstring() + L"\" " + arguments;
    STARTUPINFOW startup = {sizeof(startup)};
    PROCESS_INFORMATION process = {};
    if (!CreateProcessW(exe.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr,
                        app.c_str(), &startup, &process)) {
      throw Message{L"Talfooz could not be started."};
    }
    AllowSetForegroundWindow(process.dwProcessId);
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    return 0;
  } catch (const Message& message) {
    MessageBoxW(nullptr, message.text.c_str(), L"Talfooz", MB_ICONERROR | MB_SETFOREGROUND);
  } catch (const std::exception&) {
    MessageBoxW(nullptr, L"Talfooz could not be unpacked. Restart the PC and try again.",
                L"Talfooz", MB_ICONERROR | MB_SETFOREGROUND);
  }
  return 1;
}
