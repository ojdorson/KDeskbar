# KDeskbar for Fedora (COPR). Build: see packaging/README.md.
%global theme_commit 246fcf9dac64d7e29922d8ab376736147f2483c3
%global theme_short  %(c=%{theme_commit}; echo ${c:0:7})

Name:           kdeskbar
Version:        1.0
Release:        1%{?dist}
Summary:        Haiku-style desktop for KDE Plasma 6, with a Tab Rail, Dock and Mission Control
License:        MIT
URL:            https://github.com/ojdorson/KDeskbar
Source0:        %{url}/archive/v%{version}/KDeskbar-%{version}.tar.gz
Source1:        https://github.com/geraldgreiling/haiku-plasma-theme/archive/%{theme_commit}/haiku-plasma-theme-%{theme_short}.tar.gz

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  extra-cmake-modules
BuildRequires:  kdecoration-devel
BuildRequires:  kf6-kcoreaddons-devel
BuildRequires:  qt6-qtbase-devel
BuildRequires:  python3

Requires:       plasma-workspace >= 6.8
Requires:       kwin
Requires:       layer-shell-qt
Requires:       kpipewire
Requires:       plasma5support
Requires:       plasma-pa
Requires:       plasma-milou
Requires:       kf6-kitemmodels
Requires:       kf6-kcmutils
Requires:       kf6-kconfig
Requires:       kde-cli-tools
Requires:       qt6-qtdeclarative
Requires:       python3
Requires:       systemd
# download and copy progress on the Tab Rail's tabs
Recommends:     python3-gobject
# trackpad gestures (from the silvigarabis/inputactions COPR)
Suggests:       inputactions-standalone
# the upstream theme's own package of the two compiled parts, if it ever exists here
Conflicts:      haiku-plasma-theme-plugins

%description
KDeskbar turns KDE Plasma 6 (on Wayland) into a Haiku/BeOS-style desktop: the Deskbar with its
menu and shelf, or a Tab Rail with one Haiku tab per window, a macOS-style Dock, Mission
Control, App Exposé, live workspace thumbnails and trackpad gestures. It includes the Haiku
Plasma theme by Gerald Greiling (window decoration, application style, colors, icons, cursors).

After installing, each person turns it on with: kdeskbar-setup

%prep
%setup -q -n KDeskbar-%{version}
%setup -q -T -D -a 1 -n KDeskbar-%{version}
mv haiku-plasma-theme-%{theme_commit} theme-src
for p in theme/patches/*.patch; do patch -d theme-src -p1 < "$p"; done

%build
for part in decoration:deco style:style; do
    cmake -S theme-src/${part%%:*} -B theme-src/build/${part##*:} -DCMAKE_BUILD_TYPE=Release \
          -DCMAKE_C_FLAGS="%{optflags}" -DCMAKE_CXX_FLAGS="%{optflags}" -DCMAKE_SHARED_LINKER_FLAGS="%{build_ldflags}"
    cmake --build theme-src/build/${part##*:} %{?_smp_mflags}
done

%install
scripts/install-files.sh --prefix %{_prefix} --destdir %{buildroot} --theme-src theme-src \
    --plugin-dir %{_qt6_plugindir}
cp -p theme-src/LICENSE LICENSE.haiku-plasma-theme

%files
%license LICENSE NOTICE.md LICENSE.haiku-plasma-theme
%doc README.md
%{_bindir}/kdeskbar-setup
%{_bindir}/kdeskbar-ctl
%{_datadir}/kdeskbar/
%{_datadir}/plasma/plasmoids/io.github.ojdorson.kdeskbar.*/
%{_datadir}/kwin/scripts/kdeskbar-peek/
%{_datadir}/kwin/effects/kdeskbar-peek-nudge/
%{_datadir}/color-schemes/HaikuR1.colors
%{_datadir}/plasma/desktoptheme/haiku/
%{_datadir}/plasma/look-and-feel/org.haiku.desktop/
%{_datadir}/aurorae/themes/Haiku/
%{_datadir}/icons/Haiku/
%{_datadir}/icons/Haiku-Cursors/
%{_qt6_plugindir}/org.kde.kdecoration3/org.haiku.decoration.so
%{_qt6_plugindir}/styles/libhaikustyle.so

%changelog
* Thu Dec 24 2026 KDeskbar contributors - 1.0-1
- First package
