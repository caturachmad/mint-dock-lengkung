#!/usr/bin/env bash
# Lepas semua yang dipasang setup.sh. Paket apt, font, dan ikon dibiarkan.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
C="$HOME/.config/conky/kolom-tanggal"
D="$HOME/.local/share/dock-lengkung"

pkill -f "$C/" || true
pkill -f "$D/dock.py" || true
pkill -f "$D/tambahan.py" || true

# kembalikan tema ikon dan panel
if [[ -f "$C/setelan-lama.txt" ]] && command -v gsettings >/dev/null; then
  while read -r kunci nilai; do
    case "$kunci" in
      icon-theme) gsettings set org.cinnamon.desktop.interface icon-theme "$nilai" ;;
      panels-autohide) gsettings set org.cinnamon panels-autohide "$nilai" ;;
    esac
  done < "$C/setelan-lama.txt"
fi

rm -f -- "$HOME/.config/autostart/conky-kolom-tanggal.desktop" \
  "$HOME/.config/autostart/dock-lengkung.desktop" \
  "$HOME/.local/share/applications/atur-dock.desktop"
rm -f -- "$C/tanggal.sh" "$C/tanggal.conf" "$C/cuaca.sh" "$C/info.conf" "$C/mulai.sh" "$C/setelan-lama.txt"
rm -f -- "$HOME/.config/autostart/dock-tambahan.desktop"
rm -f -- "$D/tambahan.py" "$D/tambahan.log" "$D/menu-posisi.txt"
rm -f -- "$D/dock.py" "$D/panel.py" "$D/aplikasi.txt" "$D/dock.log" "$D/setelan.json" "$D/tombol.sh"
rmdir -- "$C" "$D" 2>/dev/null || true
bash scripts/tombol.sh --hapus
echo "Selesai dilepas."
