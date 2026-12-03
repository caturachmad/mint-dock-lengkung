#!/usr/bin/env bash
# Tombol jendela bulat ala macOS (kuning = minimize, hijau = maximize, merah = tutup).
# Posisi tetap mengikuti setelanmu (bawaan Mint: kanan atas).
# Pasang : bash scripts/tombol.sh
# Hapus  : bash scripts/tombol.sh --hapus
set -euo pipefail
AWAL='/* >>> tombol-macos >>> */'
AKHIR='/* <<< tombol-macos <<< */'

bersihkan() {  # buang blok lama milik skrip ini, isi lain dibiarkan
  [[ -f "$1" ]] || return 0
  sed -i '\|>>> tombol-macos >>>|,\|<<< tombol-macos <<<|d' "$1"
}

warna() {  # $1 = selector, $2 = warna, $3 = akhiran selector ikon
  cat <<CSS
$1 {
  background-color: transparent; border: none; box-shadow: none;
  background-image: radial-gradient(circle closest-side, $2 0%, $2 68%, transparent 74%);
  color: transparent; -gtk-icon-shadow: none; text-shadow: none;
}
$1:hover, $1:active { color: rgba(0, 0, 0, 0.65); background-color: transparent;
  background-image: radial-gradient(circle closest-side, $2 0%, $2 68%, transparent 74%); }
$1:backdrop { color: transparent;
  background-image: radial-gradient(circle closest-side, #6b6b6b 0%, #6b6b6b 68%, transparent 74%); }
CSS
}

blok3() {
  echo "$AWAL"
  warna 'button.titlebutton.minimize' '#febc2e'
  warna 'button.titlebutton.maximize' '#28c840'
  warna 'button.titlebutton.close' '#ff5f57'
  echo "$AKHIR"
}

blok4() {
  echo "$AWAL"
  for p in 'minimize #febc2e' 'maximize #28c840' 'close #ff5f57'; do
    read -r n c <<<"$p"
    cat <<CSS
windowcontrols > button.$n > image {
  background-color: $c; border-radius: 100%; color: transparent;
  min-width: 14px; min-height: 14px; padding: 2px; -gtk-icon-size: 10px;
}
windowcontrols > button.$n:hover > image { background-color: $c; color: rgba(0, 0, 0, 0.65); }
windowcontrols > button.$n:backdrop > image { background-color: #6b6b6b; color: transparent; }
CSS
  done
  echo "$AKHIR"
}

for v in 3 4; do
  F="$HOME/.config/gtk-$v.0/gtk.css"
  mkdir -p "$(dirname "$F")"
  if [[ -f "$F" && ! -f "$F.sebelum-tombol" ]]; then cp -- "$F" "$F.sebelum-tombol"; fi
  bersihkan "$F"
  if [[ "${1:-}" != "--hapus" ]]; then "blok$v" >> "$F"; fi
done

if [[ "${1:-}" == "--hapus" ]]; then echo "Blok tombol dihapus."; else echo "Tombol terpasang."; fi
echo "Tekan Alt+F2, ketik r, lalu Enter. Setelah itu tutup dan buka lagi aplikasimu."
