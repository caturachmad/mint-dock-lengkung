#!/usr/bin/env bash
# Pasang semua: desktop, dock, panel Atur Tampilan, tombol jendela.
#   bash setup.sh                     semua
#   KOTA=Bandung bash setup.sh        ganti kota cuaca
#   bash setup.sh --tanpa-tombol      tombol jendela tidak diubah
set -euo pipefail
[[ $EUID -ne 0 || "${IZINKAN_ROOT:-}" == 1 ]] || { echo "Jalankan tanpa sudo." >&2; exit 1; }
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
TOMBOL=1
case "${1:-}" in
  "") ;;
  --tanpa-tombol) TOMBOL=0 ;;
  *) echo "Opsi tidak dikenal: $1" >&2; exit 1 ;;
esac
bash scripts/desktop.sh
bash scripts/dock.sh
bash scripts/panel.sh
bash scripts/tambahan.sh
if (( TOMBOL )); then bash scripts/tombol.sh; fi
echo
echo "Semua terpasang. Logout lalu login lagi."
