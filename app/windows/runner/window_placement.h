#ifndef RUNNER_WINDOW_PLACEMENT_H_
#define RUNNER_WINDOW_PLACEMENT_H_

#include <windows.h>

// Where the window was last time: position, size, and whether it was
// maximised. Fills the screen the first time, and never opens minimised or on
// a monitor that is gone.
WINDOWPLACEMENT LoadWindowPlacement(HWND window);

// Remembers where the window is now.
void SaveWindowPlacement(HWND window);

#endif  // RUNNER_WINDOW_PLACEMENT_H_
