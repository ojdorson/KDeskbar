# KDeskbar

A Haiku/BeOS-style desktop for KDE Plasma 6 on Wayland: the Deskbar, or a Tab Rail with one Haiku
tab per window, plus a macOS-style Dock, Mission Control, App Exposé, live workspace thumbnails and
trackpad gestures. Made on Fedora 45 with Plasma 6.8 and Qt 6.12.

## Install

**What it needs:** KDE Plasma 6.8 or newer, on Wayland. `scripts/check-requirements.sh` checks a
system and names anything that's missing.

| Distribution | Plasma (Dec 2026) | Status |
|---|---|---|
| Fedora 45 | 6.8 | Made and used here: everything tested |
| Fedora 44, Arch Linux (and EndeavourOS, CachyOS…), openSUSE Tumbleweed, KDE neon | 6.8 | Should work: same Plasma. Packages and theme parts build on Arch and Tumbleweed; not yet run in a desktop session there |
| Debian testing, Ubuntu 26.04 / Kubuntu | 6.7 / 6.6 | Builds, but older than KDeskbar is tested on: may need fixes |
| openSUSE Leap 16, Debian 13 and other older releases | 6.4 or earlier | Too old |
| Any X11 session | | No: it needs Wayland |

**From this repository** (any of the above, for one person):

```sh
git clone https://github.com/ojdorson/KDeskbar && cd KDeskbar
./install.sh            # checks the system, builds the theme parts, installs into ~/.local,
                        # asks for sudo once (two files in Qt's plugin folder), turns KDeskbar on
```

`./install.sh` takes the same choices as `kdeskbar-setup` (below); if something is missing it
prints the exact install command for your distribution. Log out and back in once afterwards.
`./uninstall.sh` turns KDeskbar off (Breeze, Plasma's default panel) and removes it again.

**As a package:** `packaging/` has a Fedora spec (for COPR), an Arch PKGBUILD (for the AUR) and
the KDE Store files; see `packaging/README.md`. After installing a package, each person runs
`kdeskbar-setup` once.

**Turning it on and off:** `kdeskbar-setup [LAYOUT] [--keep-panels] [--no-theme]` applies the Haiku
look, the KWin parts, the gestures and a layout (`rail-top`, the default, `rail-bottom`, `modern` or
`classic`). The first time, it replaces Plasma's own panel (`--keep-panels` keeps it). It backs up
what it changes in `~/.config/kdeskbar/`. `kdeskbar-setup --remove` turns it all off again.

**Optional extras**, installed separately:
- **Trackpad gestures:** [InputActions](https://github.com/taj-ny/InputActions): on Fedora the
  `silvigarabis/inputactions` COPR (`inputactions-standalone`), on Arch the AUR's
  `inputactions-kwin`. `kdeskbar-setup` sets up the gestures when it finds it.
- **Workspaces that come and go:** the KWin scripts MACsimize6 and Dynamic Workspaces (below).

## What's in it

- **Window decoration and app style:** yellow tab-only title bars and gray bevelled widgets, from
  [haiku-plasma-theme](https://github.com/geraldgreiling/haiku-plasma-theme),
  pinned to `246fcf9`, plus one small patch.
- **Deskbar:** a compact panel in the top-right corner. From the top down:
  - **Menu button:** a full-width button with your distribution's logo (its wordmark if it ships
    one, otherwise its round logo). It opens a cascading
    menu to the left of the Deskbar: a search field (Plasma's KRunner search; just start
    typing), About This System, recent items, app categories and Power / Session.
    Keyboard navigation works, and Meta opens it.
  - **System tray:** one row, every entry always shown, so there's no `<` arrow row.
  - **Shelf:** a recessed box with a per-CPU and memory meter (like ProcessController),
    a workspaces icon and the clock. Click the time for the date, or the meter to open
    System Monitor. Click the workspaces icon for the next workspace, right-click for
    the previous one, or scroll over it.
  - **Quick Launch row.**
  - **Teams (running apps):** our own widget. Each app lists its windows underneath, with
    an expander, tiny window tabs (yellow = front, gray = hidden) and speedlines for
    windows on other workspaces. One click brings forward a single-window app; an app
    with several windows opens Haiku's window menu; middle-click starts a new copy;
    right-click for more; drop a file on an app to open it there. It can also show apps
    as a row of small icons.
  - **Media strip:** appears below the apps only while something is playing or paused,
    in any player that works with Plasma's media controls, browsers included. It shows the title,
    a live level meter of what you hear, PipeWire's real latency, track progress, and
    previous / play-pause / next. Click the title to bring the player forward.
  - **Visibility:** *Dodge windows*, so it reserves no screen space.
- **Layouts:** pick one from the menu button's right-click *Deskbar Layout* submenu, or run
  `kdeskbar-setup LAYOUT`. Each layout keeps its own
  widget settings (in `~/.config/kdeskbar/`).
  - **Modern Deskbar:** the Deskbar above, with everything KDeskbar adds.
  - **Classic Deskbar:** as close to Haiku's own as possible: no search, no media strip, no workspaces icon.
  - **Tab Rail at the Bottom / at the Top:** a capsule in the top-right corner
    (media icon when the rail is on top, tray, shelf, and a round logo button that overhangs
    the capsule, with your distribution's logo) plus the Tab Rail: full width along the bottom,
    or from the top-left corner growing to the right. The top rail reserves its strip; only
    full-screen windows cover it.
    - **Rail:** no background; the tabs are drawn like the window decoration's tabs, and
      everything scales with the rail's height (`apply-layout.sh rail bottom --height 36`).
    - **Workspaces:** a small stack of desktop cards, the current workspace's number on top. Rest
      the pointer on it a moment, or drag a tab onto it, and the stack deals itself out where it is into a row of live
      workspaces, 8× by default (*Grows to* in the rail menu; the row always fits the screen).
      Click one to go there, or drop the tab on one to move that window. The wheel steps through
      them. With Dynamic Workspaces (below) the empty last workspace shows as **+**: drop a window
      there for a new workspace.
    - **Quick Launch:** favorites, three at a time: small and faded, medium, then large in First
      Position by the divider. On a bottom rail (no Dock) the running apps follow the divider,
      mirrored: First Position, medium, small and faded.
      - The pointer anywhere over a side doubles its First Position icon, with its name.
      - Scroll to cycle the side: the icons swell and shrink smoothly as they pass through First
        Position, which shows the app's name and where it is in the list ("3 / 8").
      - Drag a favorite along the rail to reorder it.
      - A click anywhere over a side is for First Position: open it, or show it if it's running.
        Right-click: its menu (Keep in / Remove from Dock, Quit…). Middle-click: its App Exposé.
      - Drop an app on the favorites to add it. The favorites are the Dock's too.
    - **Dock** (rail on top): a macOS-style Dock centered on the bottom edge, stepping aside for
      windows: every favorite | every running app, magnified under the pointer, on a Haiku-gray
      shelf. Click opens or shows; a launch bounces; right-click for the same menu. Drag a
      favorite along the Dock to reorder it. The menu button at its left end opens the menu just
      above it. It steps aside only when a window overlaps it.
    - **Tabs:** one per window. Minimized windows keep their tab, in gray; a tab goes away only when
      its window closes. Hover a tab (it pulses first) for its live preview, big, centered; Esc
      closes it.
      Middle-click: App Exposé. Right-click: a Haiku-style menu.
    - **Stacks:** when the rail fills up, the apps with the most windows fold into one tab, with up
      to two more behind it and a count.
      - Hover (or press and hold): the stack as a pile of windows in the middle of the screen.
      - Scroll over the tab or the pile, or use the arrow keys: deal through them.
      - Left-click the tab or the pile (or Enter): the top window comes back, on top of everything.
        With no pile showing, a left-click is the stack's front window.
      - Click anywhere else, press Esc, or leave it alone for about two seconds: it goes away, and
        the stack's front tab is the window you stopped on; nothing is revealed.
      - Middle-click, or Ctrl + right-click, on the tab or the pile: App Exposé.
      - Right-click: the menu, as for any tab.
      - Drag the stack onto the workspaces icon to move all of its windows.
    - **Mission Control:** three fingers up on the trackpad. The current workspace's windows fly
      from where they are into a spread, grouped by app, over the blurred desktop picture, under
      a bar of every workspace: just their names until the pointer reaches the top, then live
      thumbnails of each one, its windows as they are now. Hover a window for its title; click it to bring it forward. Click
      a workspace to go there, drag a window onto one to move it (or onto **+** for a new one),
      hover one for its **×** to remove it. Esc, a click on the background, or three fingers up
      again: everything flies back.
    - **App Exposé:** three fingers down (the active app), middle-click a tab, stack or Dock icon,
      or Ctrl + right-click. All of the app's windows on this workspace spread out, hidden ones
      included (tagged *Hidden*), with Hide / Reveal / Close All at the top. Rest the pointer on a
      window, or press Space, to see it at full size.
    - **Menu button:** left-click the menu. Right- or middle-click: Capsule Size, Capsule Behavior
      and Deskbar Layout as submenus, then the button's settings. The Dock's menu button does the
      same.
    - **Dock menu:** right-click the Dock's shelf (the separators or the ends), or pick *Dock
      Options…* at the bottom of any app's menu in the Dock: size (48–80), visibility (always
      visible, steps aside for windows, or hides and returns at the edge), how much the icons
      magnify, and the Dock's settings page. Size and visibility apply at once and are kept for
      the next layout switch.
    - **Rail menu:** right-click the workspaces icon, or any empty part of the rail: the rail's edge
      (top or bottom), its height, the workspaces icon and how much it grows, the tab preview
      delay, and the rail's settings page.
    - **Favorites** are one list, shared by the rail's Quick Launch and the Dock. A green dot marks
      a running favorite, a red dot a running app that isn't one. Clicking a running app brings
      back its most recently active window.
    - **Middle-click** means App Exposé everywhere (tabs, stacks, the pile, Quick Launch, the
      Dock); **Ctrl + right-click** does the same.
    - **Sound and progress:** a speaker on tabs and previews while a window plays sound; click it to
      pause (or mute, if there's nothing to pause). Downloads and copies fill the tab;
      a playing track or video runs a line along it. Progress comes from the small
      `kdeskbar-progress` user service.
    - **Dragging a file** over a tab: it pulses, then brings the window forward to drop into.
    - **Media tab** at the right end of the bottom rail, with optional picture in picture
      above it (right-click it). In the capsule, the media shows as a pulsing icon or a small
      live preview (right-click to switch); hovering it shows the bigger preview.
    - **Capsule size:** window-tab height (it stays on top, beside the window tabs), or 125% / 150%
      of it, then on top, stepping aside for windows, or hidden until the pointer reaches
      the top edge (`apply-layout.sh --capsule 150 --capsule-mode autoraise`).
- **Tray icons:** Haiku-style volume, notifications, clipboard, Bluetooth, brightness and
  night light, Wi-Fi and battery, with every state each icon has.
- **Mouse Tiler** KWin script.

## Working on KDeskbar

```sh
scripts/install-files.sh --no-plugins && systemctl --user restart plasma-plasmashell.service
```

installs the widgets and helpers from this checkout into `~/.local` (the compiled theme parts
only change with `theme/build-plugins.sh`). If title bars fall back to Breeze after a system
upgrade, Qt has had a minor-version upgrade ("uses incompatible Qt library" in KWin's log): run
`./install.sh` again, or rebuild your package.

```
plasmoids/  the widgets: io.github.ojdorson.kdeskbar.button (menu button and menu), .shelf, .teams
            (running apps and windows), .media (media strip, icon, tab, live preview) and .tabrail
            (the Tab Rail, the Dock, Mission Control and App Exposé)
kwin/       KDeskbar Peek (KWin script) and KDeskbar Peek Nudge (KWin effect)
deskbar/    kdeskbar-setup, the layouts (apply-layout.sh and its .js parts), and the helpers:
            kdeskbar-ctl (gestures), -logo, -wallpaper, -progress (tab progress)
gestures/   the InputActions configuration
theme/      the pinned upstream theme build, its patch, and extra/ (solid and see-through panels)
icons/      the tray icon generators
scripts/    install-files.sh (shared by install.sh and the packages), check-requirements.sh
packaging/  Fedora spec, Arch PKGBUILD, KDE Store files
contrib/    the maker's own laptop settings and Mouse Tiler installer; not part of the setup
```

## Notes and limits

- **Tray order:** Plasma's tray order is fixed: by category, then by name. You can't rearrange it.
- **Window shading:** KWin 6.8 removed it, so double-clicking a tab minimises instead.
- **Menu popups:** Qt Quick Controls `Menu` popups can't open outside a Plasma panel on Wayland,
  so the menu is built from `PlasmaCore.Dialog` windows.
- **Media strip meter:** Plasma reads the level after the output volume, so the meter uses
  automatic gain; it shows how loud the sound is now compared with the last few seconds, not absolute level.
- **Panel transparency:** the Haiku style turned adaptive transparency off, which made every panel
  "translucent". KDeskbar turns it on and adds `solid/` (the normal Haiku panel) and `translucent/`
  (empty) panel backgrounds, then sets the Deskbar and capsule to Opaque and the rail to Translucent.
- **Capsule visibility:** Plasma 6 has no "windows can cover" mode, so a taller capsule can stay on
  top, dodge windows or auto-hide.
- **Haptics:** the laptop's touchpad has no haptic motor, so the pulse before a preview or a raise is
  visual only.
- **Logos:** the menu button shows your distribution's own logo, as the distribution ships it.
  KDeskbar is inspired by Haiku, BeOS and macOS, and isn't affiliated with Haiku, Inc., Apple or
  any distribution. Licenses: `LICENSE` (MIT) and `NOTICE.md`.

## Trackpad gestures

KDeskbar sets up [InputActions](https://wiki.inputactions.org/main/) with macOS's gestures, when
it's installed (see Install): `kdeskbar-setup` puts `gestures/config.yaml` in
`~/.config/inputactions/` (unless you've written your own) and, for the standalone version,
starts `inputactions-client` at login.

| Gesture | Does |
|---|---|
| three fingers up | Mission Control (again, or Esc, to leave) |
| three fingers down | App Exposé for the active app |
| three fingers left / right | the next workspace to the right / left |
| pinch in, thumb and three fingers | Launchpad: the menu |
| spread them | show the desktop |

`kdeskbar-ctl mission | expose | launchpad` is what they call, so you can bind it to
keys too. Without a Tab Rail (Modern or Classic Deskbar) KWin's Overview and Present Windows
stand in for Mission Control and App Exposé.

## Workspaces that come and go

Two KWin scripts, from the KDE Store or GitHub, make workspaces work as on macOS:

- [MACsimize6](https://github.com/Ubiquitine/MACsimize6): a full-screen window gets a workspace of
  its own, next to the one it came from, gone again when it leaves full screen or closes.
  (KDeskbar's setup turns off its *maximized windows too* option.)
- [Dynamic Workspaces](https://github.com/maurges/dynamic_workspaces): there is always one empty
  workspace at the end; move a window there and a new one appears; empty ones go away. Version
  3.2.0 names new workspaces "undefined" on Plasma 6.8: in its `contents/code/main.js`, change
  `createDesktop(workspace.desktops.length, undefined)` to `createDesktop(workspace.desktops.length, "")`.

KDeskbar's own KWin script, **KDeskbar Peek** (`kwin/kdeskbar-peek`, installed and switched on by
`kdeskbar-setup`), covers the gap that leaves: over a full-screen window, push the pointer into
either top corner and the window steps behind the panels (it isn't resized), and its effect,
**KDeskbar Peek Nudge** (`kwin/kdeskbar-peek-nudge`), slides its picture down out of their way,
so the Tab Rail and the Capsule show above it. Move back down past them, or bring another window
forward, and it slides back up to the front. (Only the picture moves: click the panels, not the
window, while it's down.)

