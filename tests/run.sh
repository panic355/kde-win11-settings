#!/bin/sh
# Runs the QML unit tests headless.
cd "$(dirname "$(readlink -f "$0")")"
python3 -I test_bridge_config.py || exit 1
python3 -I test_ini.py || exit 1
python3 -I test_optiscaler_cmds.py || exit 1
python3 -I test_bgmod_clean.py || exit 1
python3 -I test_hypr.py || exit 1
python3 -I test_input.py || exit 1
python3 -I test_look.py || exit 1
python3 -I test_rest.py || exit 1
python3 -I test_setups.py || exit 1
python3 -I ../tools/gen-search-index.py --check || exit 1
QT_QPA_PLATFORM=offscreen exec /usr/lib/qt6/bin/qmltestrunner -input . "$@"
