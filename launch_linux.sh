#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXE="$SCRIPT_DIR/StandKnife.exe"
PROTON_DIR="$HOME/.local/share/Steam/compatibilitytools.d/Proton-Experimental-XPRESS"
STEAM_DIR="$HOME/.local/share/Steam"
COMPAT_DATA="$HOME/.local/share/StandKnife-Proton"

if [[ ! -f "$EXE" ]]; then
    echo "Ошибка: не найден файл $EXE" >&2
    exit 1
fi

if [[ ! -x "$PROTON_DIR/proton" ]]; then
    echo "Ошибка: не найден кастомный Proton в $PROTON_DIR" >&2
    exit 1
fi

case "${1:-}" in
    --kill)
        WINEPREFIX="$COMPAT_DATA/pfx" "$PROTON_DIR/files/bin/wineserver" -k 2>/dev/null || true
        echo "Процессы StandKnife / wineserver остановлены."
        exit 0
        ;;
    --log)
        export PROTON_LOG=1
        export PROTON_LOG_DIR="$SCRIPT_DIR"
        echo "Логирование Proton включено -> $SCRIPT_DIR"
        ;;
esac

mkdir -p "$COMPAT_DATA"

export STEAM_COMPAT_DATA_PATH="$COMPAT_DATA"
export STEAM_COMPAT_CLIENT_INSTALL_PATH="$STEAM_DIR"

cd "$SCRIPT_DIR"
exec "$PROTON_DIR/proton" waitforexitandrun "$EXE"
