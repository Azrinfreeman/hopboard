#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <algorithm>
#include <filesystem>
#include <memory>

#include "flutter_window.h"
#include "utils.h"
#include "updater.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // The helper never creates an app window or takes the single-instance mutex.
  if (const auto update = RunUpdateHelper()) return *update;
  auto arguments = GetCommandLineArguments();
  const bool start_hidden =
      std::find(arguments.begin(), arguments.end(), "--start-in-tray") !=
      arguments.end();
  // One process owns this user's identity, clipboard listener, and tray icon.
  HANDLE instance_mutex = CreateMutexW(nullptr, FALSE, L"Local\\LocalClipboard.v1");
  const DWORD mutex_error = GetLastError();
  const std::unique_ptr<void, decltype(&CloseHandle)> mutex_guard(instance_mutex, CloseHandle);
  if (!instance_mutex) return EXIT_FAILURE;
  if (mutex_error == ERROR_ALREADY_EXISTS) {
    HWND existing = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Hopboard");
    if (existing && !start_hidden) {
      ShowWindow(existing, SW_RESTORE);
      SetForegroundWindow(existing);
    }
    return EXIT_SUCCESS;
  }
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  wchar_t executable[32768];
  const DWORD length = GetModuleFileNameW(nullptr, executable, 32768);
  if (!length || length >= 32768) {
    return EXIT_FAILURE;
  }
  const auto data = std::filesystem::path(executable).parent_path() / L"data";
  flutter::DartProject project(data.wstring());
  project.set_dart_entrypoint_arguments(std::move(arguments));

  FlutterWindow window(project, start_hidden);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1100, 800);
  if (!window.Create(L"Hopboard", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
