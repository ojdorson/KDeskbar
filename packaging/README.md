# Packaging KDeskbar

Every package installs the same files, with `scripts/install-files.sh --prefix /usr --destdir …`,
and builds the two compiled theme parts (window decoration, application style) from the pinned
upstream commit with `theme/patches/` applied. Settings are per person: after installing, each
person runs `kdeskbar-setup`.

Before the first release, tag it: `git tag v1.0 && git push --tags` (the spec and PKGBUILD
download `…/archive/v1.0`). When the theme commit in `theme/build-plugins.sh` changes, change it
in both files too.

## Fedora (COPR)

`fedora/kdeskbar.spec`. Try it locally:

```sh
spectool -g -R packaging/fedora/kdeskbar.spec
rpmbuild -ba packaging/fedora/kdeskbar.spec
```

For COPR: create a project, add a package built from this Git repository with the spec path
`packaging/fedora/kdeskbar.spec` (method "SCM", type "rpkg" or "make srpm"), and enable the
Fedora 44 and 45 chroots. Users then run `sudo dnf copr enable <you>/kdeskbar && sudo dnf install
kdeskbar`. The package must be rebuilt after each Qt minor-version upgrade in Fedora (KWin then
logs "uses incompatible Qt library" and title bars fall back to Breeze).

## Arch Linux (AUR)

`arch/PKGBUILD`. Try it locally with `makepkg -si` in a copy of that folder. For the AUR: fill in
`sha256sums` with `updpkgsums`, write `.SRCINFO` with `makepkg --printsrcinfo > .SRCINFO`, and
push both to `ssh://aur@aur.archlinux.org/kdeskbar.git`. It conflicts with the upstream theme's
own `haiku-plasma-theme-plugins`, which installs the same two compiled parts.

## KDE Store

`kde-store/make-store-packages.sh` writes `dist/store/`: one `.plasmoid` per widget,
`kdeskbar-peek.kwinscript` and `kdeskbar-peek-nudge.kwineffect`. Upload each to its category
(Plasma 6 Applets, KWin Scripts, KWin Effects). The Store installs them one at a time, without
the helpers, layouts, theme or gestures, so on their own:

- the Tab Rail and the button work, but without the layout switcher, the distribution logo or
  the wallpaper in Mission Control (they fall back to Plasma's own icon and a plain background);
- say so in each description, and link to this repository for the full install.

## Tested (December 2026)

- Fedora 45: the RPM builds with `rpmbuild` and contains every file; the user install runs daily.
- Arch Linux: the PKGBUILD builds with `makepkg` in a container; every dependency exists.
- openSUSE Tumbleweed, Debian testing, Ubuntu 26.04: the build tools in `scripts/distro.sh`
  install, the theme parts compile, and `install-files.sh` completes, in containers.
