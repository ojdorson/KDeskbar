# Sourced by the other scripts: which distribution, and its package names.
#   DISTRO_ID DISTRO_NAME PKG_INSTALL PKG_BUILD (the build tools) PKG_GI (Python GObject)
. /etc/os-release 2>/dev/null || true
DISTRO_ID="${ID:-unknown}"; DISTRO_NAME="${PRETTY_NAME:-$DISTRO_ID}"
family="$DISTRO_ID ${ID_LIKE:-}"
case "$family" in
    *fedora*|*rhel*)
        PKG_INSTALL="sudo dnf install"
        PKG_BUILD="cmake make gcc-c++ git extra-cmake-modules kdecoration-devel qt6-qtbase-devel kf6-kcoreaddons-devel"
        PKG_GI="python3-gobject" ;;
    *arch*)
        PKG_INSTALL="sudo pacman -S --needed"
        PKG_BUILD="cmake make gcc git extra-cmake-modules kdecoration qt6-base kcoreaddons"
        PKG_GI="python-gobject" ;;
    *suse*)
        PKG_INSTALL="sudo zypper install"
        PKG_BUILD="cmake make gcc-c++ git kf6-extra-cmake-modules kdecoration6-devel qt6-base-devel kf6-kcoreaddons-devel"
        PKG_GI="python3-gobject" ;;
    *debian*|*ubuntu*)
        PKG_INSTALL="sudo apt install"
        PKG_BUILD="cmake make g++ git extra-cmake-modules libkdecorations3-dev qt6-base-dev libkf6coreaddons-dev"
        PKG_GI="python3-gi" ;;
    *)
        PKG_INSTALL="(your package manager)"
        PKG_BUILD="cmake, a C++ compiler, git, extra-cmake-modules and the KDecoration3, Qt 6 Base and KF6 CoreAddons development files"
        PKG_GI="Python GObject bindings" ;;
esac
