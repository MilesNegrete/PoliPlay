#pragma once

#include <flutter/binary_messenger.h>
#include <windows.h>

constexpr UINT kMusicEvent = WM_APP + 39;
void RegisterMusicPlayer(flutter::BinaryMessenger* messenger, HWND window);
void DispatchMusicEvent(flutter::BinaryMessenger* messenger, WPARAM event);
