#!/usr/bin/env bash
# KDeskbar: Haiku/BeOS-style KDE Plasma 6 desktop.
#   ./install.sh                 everything (prints the two sudo commands for the compiled plugins)
#   ./install.sh --replace-stock also remove the stock bottom panel
# Individual steps live in theme/, icons/, deskbar/ and system/.
set -euo pipefail
cd "$(dirname "$0")"
theme/build-plugins.sh
theme/install-theme-data.sh
icons/install-icons.sh
deskbar/install-widgets.sh
system/apply-settings.sh
deskbar/apply-deskbar.sh "$@"
echo
echo "Done. If the build step printed 'sudo install' lines, run them, then log out and back in."
