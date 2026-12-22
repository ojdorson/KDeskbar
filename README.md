# KDeskbar

A Haiku/BeOS-style desktop for KDE Plasma 6 (Wayland), built on Fedora 45 /
Plasma 6.8 / Qt 6.12.

- **Window decoration and app style:** yellow tab-only title bars and grey bevelled widgets, from
  [haiku-plasma-theme](https://github.com/geraldgreiling/haiku-plasma-theme),
  pinned to `246fcf9`, plus one small patch.
- **Deskbar:** a compact panel in the top-right corner. From the top down:
  - **FEDORA leaf menu:** a full-width button with a Haiku-style wordmark. It opens a cascading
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
    an expander, tiny window tabs (yellow = front, grey = hidden) and speedlines for
    windows on other workspaces. One click brings forward a single-window app; an app
    with several windows opens Haiku's window menu; middle-click starts a new copy;
    right-click for more; drop a file on an app to open it there. It can also show apps
    as a row of small icons.
  - **Visibility:** *Dodge windows*, so it reserves no screen space.
- **Tray icons:** Haiku-style volume, notifications, clipboard, Bluetooth, brightness and
  night light, Wi-Fi and battery, with every state each icon has.
- **Mouse Tiler** KWin script.

## Rebuild / reinstall

```sh
# build dependencies (once)
sudo dnf install cmake gcc-c++ extra-cmake-modules kdecoration-devel \
                 qt6-qtbase-devel kf6-kcoreaddons-devel git
./install.sh                    # add --replace-stock to remove Plasma's default bottom panel
# then run the two `sudo install …` lines it prints, and log out and back in
```

`install.sh` runs each step below in order. Each step can also be run on its own:

| Step | What it does |
|---|---|
| `theme/build-plugins.sh` | Fetches the pinned theme, applies `theme/patches/`, and builds the decoration and app-style plugins. It prints the `sudo install` commands. |
| `theme/install-theme-data.sh` | Installs the colours, Plasma style, icons, cursors and global theme for this user, and applies them. |
| `icons/install-icons.sh` | Draws the Haiku tray icons into the Haiku icon theme. |
| `deskbar/install-widgets.sh` | Installs the two widgets and regenerates the FEDORA logo. |
| `system/apply-settings.sh` | Creates four workspaces, sets the title-bar buttons and double-click action, turns off the Video Bridge and KDE Connect at login, and on AC power blanks the screen instead of sleeping. |
| `deskbar/apply-deskbar.sh` | Creates the Deskbar panel and applies its tray settings. |
| `system/install-mousetiler.sh` | Installs or upgrades Mouse Tiler. This isn't part of `install.sh`. |

### After a Fedora upgrade

If title bars fall back to Breeze, Qt has had a minor-version upgrade, and KWin's log
will say "uses incompatible Qt library". Run `theme/build-plugins.sh` again, run the two
`sudo install` lines it prints, and log out and back in.

Watch out for `dnf install` of the build dependencies: it can pull in a *partial*
system upgrade. Run a full `sudo dnf upgrade --refresh` afterwards.

## Layout

```
art/        mklogo.py builds the FEDORA button from the leaves in haiku-logo-white.svg
icons/      mkvol.py and mktray.py: tray icon generators
plasmoids/  org.haiku.deskbarbutton (button and menu), org.haiku.deskbarshelf (shelf),
            org.haiku.deskbarteams (running apps and windows)
deskbar/    panel layout script and tray settings
theme/      pinned upstream build and patches
system/     KWin settings, autostart overrides, Mouse Tiler installer
```

## Notes and limits

- **Tray order:** Plasma's tray order is fixed: by category, then by name. You can't rearrange it.
- **Window shading:** KWin 6.8 removed it, so double-clicking a tab minimises instead.
- **Menu popups:** Qt Quick Controls `Menu` popups can't open outside a Plasma panel on Wayland,
  so the leaf menu is built from `PlasmaCore.Dialog` windows.
- **Logo artwork:** the leaves in `art/haiku-logo-white.svg` come from Haiku's logo, a trademark
  of Haiku, Inc. This repo is for personal use.
