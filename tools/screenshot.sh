#!/bin/sh
# Dev helper: render pages headlessly-ish and save screenshots + QML warnings.
# usage: tools/screenshot.sh OUTDIR page[:arg] ...     (e.g. background:wpe)
APP="$(dirname "$(readlink -f "$0")")/.."
OUT="$1"; shift; mkdir -p "$OUT"
for p in "$@"; do
  f=$(echo "$p" | tr ':' '-')
  QT_LOGGING_RULES="qml.debug=true;js.debug=true" QT_FORCE_STDERR_LOGGING=1 \
    timeout 25 qml6 -a widget "$APP/main.qml" -- --page=$p --shot="$OUT/$f.png" > "$OUT/log-$f" 2>&1
  grep -v -E "^qt\.(qpa|svg)|QSizeF" "$OUT/log-$f" | sed "s|^|[$p] |" | head -15
done
