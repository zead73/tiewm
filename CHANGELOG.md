# Changelog

## 0.7.1 (2026-12-04)

- **Fixed: menus in Steam passed clicks through to what was behind them** (right-click a game, Manage, Uninstall did
  nothing). tiewm intercepted every click, also in the window already in use, and focused and restacked it again before
  passing the click on. The focused window now gets its clicks directly while nothing covers it (Alt+drag still works; with
  `focus_mode = follow` nothing changes). Scenario section 59.

## 0.7.0 (2026-11-29)

- **Window states survive a restart** of tiewm (maximized, fullscreen, shaded, above...), restore geometry included.
- **Borderless screen-sized windows** (many games) cover the panel like fullscreen ones.
- A newly opened window no longer lands above the panel until the next restack.
- **SVG application icons** (librsvg, optional) and **thumbnails of minimized windows** in Alt+Tab.
- **Alt+Tab thumbnails** when a compositor is running (`alt_tab_thumbnails`); the list otherwise.
- **Icons for windows without `_NET_WM_ICON`**: the `WM_HINTS` pixmap, else the application's PNG / XPM icon by `WM_CLASS`.
- **`_NET_WM_USER_TIME`**: a time of 0 opens without focus; optional `prevent_focus_stealing`.
- **Fullscreen across monitors** (`_NET_WM_FULLSCREEN_MONITORS`) and **per-monitor work areas for GTK** (`_GTK_WORKAREAS`).
- Theme XPMs understand a few more colour names (cyan, magenta, yellow, grey levels).
- **Windows that ask to open maximized or shaded now do.** tiewm ignored `_NET_WM_STATE_MAXIMIZED_*` and `_NET_WM_STATE_SHADED`
  set before mapping. A maximized window now appears maximized straight away, remembers the size and place it asked for, and
  returns to maximized after fullscreen. A window another window manager left maximized is adopted as maximized. Scenario
  section 50.

## 0.6.2 (2026-11-28)

- **The panel comes back over a fullscreen window that is not in use.** Any fullscreen window, even on another workspace,
  used to stop tiewm raising the panel. Now it stays under one only while that window (or its dialog) has the focus, or
  the focus is on another monitor. Scenario section 49.

## 0.6.1 (2026-11-28)

- **Fixed: a window that asks to be fullscreen before it appears now is.** tiewm ignored `_NET_WM_STATE_FULLSCREEN` set
  before mapping, so a game (under Wine / Proton, for instance) could end up with the panel on top of it. Scenario section 48.

## 0.6.0 (2026-11-28)

- **Move hints for compositors.** While a window is being dragged tiewm tells a compositor that asks for it, by owning the
  `_TIECOMP_S<screen>` selection, when the move starts (and where the window is held) and when it ends. tiecomp uses this
  for wobbly windows. With no such compositor running, nothing changes. Keyboard moves send no hint.
- **Other workspaces can be kept mapped for a compositor.** A compositor that draws them (tiecomp's desktop cube) asks with
  `_TIECOMP_CUBE`; their frames then stay mapped but take no pointer input. If it goes away, even by crashing, they are
  unmapped again. Without such a request nothing changes.

## 0.5.1 (2026-11-22)

- **Fixed a crash on windows whose `_NET_WM_STATE` property exists but is empty** (seen with Terminator). The code that reads
  a list of atoms looped from 0 to N - 1 with an unsigned N, so an empty list became a huge loop bound and read past the buffer.
  The error happened while mapping the window, which left it unmapped and invisible. Such windows are now managed normally.
  A regression test (`tools/testwin -S empty`, scenario section 45) covers it; the 335 scenario checks pass.

## 0.5 (2026-11-21)

First tagged release: xfwm4 themes drawn exactly, several monitors, workspaces, Alt+Tab list, window menu and rules, focus
follows the mouse, `_NET_WM_MOVERESIZE`, ICCCM gravity, `_NET_WM_PING`, packages for Debian / Ubuntu, Fedora / RHEL and Arch.
