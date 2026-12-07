#!/usr/bin/env bash
# Kolom tanggal + info sistem (Conky), ikon Tela-circle-nord.
# Kota cuaca: KOTA=Bandung bash scripts/desktop.sh
set -euo pipefail

DIR="$HOME/.config/conky/kolom-tanggal"
AUTO="$HOME/.config/autostart"

# kota yang sudah diatur lewat panel dipertahankan
LAMA_KOTA=$(sed -n 's/^KOTA="\(.*\)"$/\1/p' "$DIR/cuaca.sh" 2>/dev/null || true)
KOTA="${KOTA:-${LAMA_KOTA:-Purwakarta}}"
[[ "$KOTA" =~ ^[A-Za-z\ .-]+$ ]] || { echo "Nama kota hanya boleh huruf, spasi, titik, strip." >&2; exit 1; }

kurang=()
for p in conky:conky-all curl:curl git:git; do
  command -v "${p%:*}" >/dev/null || kurang+=("${p#*:}")
done
if (( ${#kurang[@]} )); then
  sudo apt update
  sudo apt install -y "${kurang[@]}"
fi

mkdir -p "$DIR" "$AUTO"

# ---------- font Exo 2 (dari GitHub Google Fonts) ----------
FONT=Ubuntu
mkdir -p "$HOME/.local/share/fonts"
TTF="$HOME/.local/share/fonts/Exo2.ttf"
if [[ -s "$TTF" ]] || curl -fsSL -o "$TTF" 'https://github.com/google/fonts/raw/main/ofl/exo2/Exo2%5Bwght%5D.ttf'; then
  fc-cache -f "$HOME/.local/share/fonts"; FONT='Exo 2'
else
  echo "Font Exo 2 gagal diunduh, pakai Ubuntu."
fi

# ---------- ukuran layar (acuan desain 1366x768) ----------
RES=$(xrandr 2>/dev/null | awk '/\*/{print $1; exit}' || true)
H=${RES#*x}; [[ "$H" =~ ^[0-9]+$ ]] || H=768
sc() { echo $(( ($1 * H + 384) / 768 )); }

# ---------- kolom tanggal melengkung ----------
cat > "$DIR/tanggal.sh" <<EOF
#!/usr/bin/env bash
export LC_TIME=C
H=$H
FONT='$FONT'
EOF
cat >> "$DIR/tanggal.sh" <<'EOF'
sc() { echo $(( ($1 * H + 384) / 768 )); }
today=$(date +%-d)
last=$(date -d "$(date +%Y-%m-01) +1 month -1 day" +%-d)
colors=(81a1c1 d8dee9 d8a48f 8fbcbb d4879c 88c0d0 c9ced8)
mapfile -t xs < <(awk -v n="$last" 'BEGIN{for(d=1;d<=n;d++) printf "%d\n", 93+41*sin(3.14159265*(d-1)/(n-1))+0.5}')
for ((d=1; d<=last; d++)); do
  x=${xs[d-1]}
  if ((d == today)); then
    printf '${voffset %d}${goto %d}${color 7fc8f0}${font %s:size=%d}%d${font %s:size=%d} %s %s${font}\n${voffset %d}' \
      "$(sc 4)" "$(sc $((x - 8)))" "$FONT" "$(sc 32)" "$d" "$FONT" "$(sc 10)" "$(date +%b)" "$(date +%a)" "$(sc 4)"
  else
    printf '${goto %d}${color %s}${font %s:size=%d}%d${font}\n' \
      "$(sc $x)" "${colors[d % 7]}" "$FONT" "$(sc 8)" "$d"
  fi
done
EOF
chmod +x "$DIR/tanggal.sh"

# ---------- cuaca (wttr.in) ----------
cat > "$DIR/cuaca.sh" <<'EOF'
#!/usr/bin/env bash
# Ganti kota di sini bila perlu.
KOTA="__KOTA__"
case "$1" in
  suhu) f='%t' ;;
  kondisi) f='%C' ;;
  *) echo "$KOTA"; exit ;;
esac
out=$(curl -fsS --max-time 8 "https://wttr.in/${KOTA// /+}?m&format=$f" 2>/dev/null) || out='-'
echo "${out#+}"
EOF
sed -i "s/__KOTA__/$KOTA/" "$DIR/cuaca.sh"
chmod +x "$DIR/cuaca.sh"

BAT=$(ls /sys/class/power_supply 2>/dev/null | grep -m1 '^BAT' || true)
DISTRO=$( . /etc/os-release && echo "$NAME $VERSION_ID" )
CINNAMON=$(cinnamon --version 2>/dev/null || echo "Cinnamon")

conf_awal() {  # $1 = x, $2 = y, $3 = lebar, $4 = tinggi
cat <<EOF
conky.config = {
  alignment = 'top_left', gap_x = $1, gap_y = $2,
  minimum_width = $3, maximum_width = $3, minimum_height = $4,
  own_window = true, own_window_type = 'normal',
  own_window_hints = 'undecorated,below,sticky,skip_taskbar,skip_pager',
  own_window_argb_visual = true, own_window_argb_value = 0,
  double_buffer = true, use_xft = true, font = '$FONT:size=$(sc 9)',
  update_interval = 2, draw_shades = false, text_buffer_size = 8192,
  border_inner_margin = 0, border_outer_margin = 0,
}
EOF
}

{
  conf_awal 0 "$(sc 108)" "$(sc 225)" "$(sc 580)"
  echo 'conky.text = [['
  echo "\${execpi 60 $DIR/tanggal.sh}"
  echo ']]'
} > "$DIR/tanggal.conf"

baris() {  # $1 = x di layar, $2 = warna, $3 = teks
  printf '${goto %d}${color %s}%s\n${voffset %d}' "$(sc $(($1 - 230)))" "$2" "$3" "$(sc 11)"
}
{
  conf_awal "$(sc 230)" "$(sc 220)" "$(sc 270)" "$(sc 360)"
  echo 'conky.text = [['
  baris 246 d8dee9 'User: ${exec whoami}'
  baris 249 d8dee9 'Time: ${time %H:%M}'
  baris 255 cfd3dc 'CPU: ${cpu cpu0}%'
  baris 256 b48ead 'RAM: ${memperc}%'
  baris 262 d4879c 'Disk: ${fs_used_perc /}%'
  baris 265 d8a48f "Weather: \${execi 900 $DIR/cuaca.sh suhu}"
  baris 265 d8b48a "Location: \${execi 3600 $DIR/cuaca.sh kota}"
  baris 266 e5d08c "Condition: \${execi 900 $DIR/cuaca.sh kondisi}"
  baris 265 a3be8c "Desktop: $CINNAMON"
  if [[ -n "$BAT" ]]; then baris 260 8fbcbb "Battery: \${battery_percent $BAT}%"
  else baris 260 8fbcbb 'Battery: -'; fi
  baris 258 81a1c1 'Storage: ${fs_used /} / ${fs_size /}'
  baris 252 b4befe "Distro: $DISTRO"
  baris 247 b48ead 'WM: Mutter (Muffin)'
  echo ']]'
} > "$DIR/info.conf"

cat > "$DIR/mulai.sh" <<EOF
#!/usr/bin/env bash
# Menunggu desktop siap saat login, lalu memastikan kedua Conky benar-benar berjalan.
pkill -f "conky -c $DIR/" || true
for i in \$(seq 1 30); do
  pgrep -x cinnamon >/dev/null && [ -n "\${DISPLAY:-}" ] && xprop -root _NET_SUPPORTING_WM_CHECK >/dev/null 2>&1 && break
  sleep 1
done
sleep 2
for nama in tanggal info; do
  for coba in 1 2 3 4 5; do
    pgrep -f "conky -c $DIR/\$nama.conf" >/dev/null && break
    conky -c "$DIR/\$nama.conf" -d >/dev/null 2>&1
    sleep 2
  done
done
EOF
chmod +x "$DIR/mulai.sh"

# ---------- autostart ----------
buat_autostart() {  # $1 = file, $2 = nama, $3 = perintah, $4 = jeda detik
cat > "$AUTO/$1" <<EOF
[Desktop Entry]
Type=Application
Name=$2
Exec=$3
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=$4
EOF
}
buat_autostart conky-kolom-tanggal.desktop "Conky Kolom Tanggal" "$DIR/mulai.sh" 5

# ---------- ikon Tela-circle nord (dari GitHub vinceliuice, versi dikunci) ----------
IKON="$HOME/.local/share/icons/Tela-circle-nord"
if [[ ! -d "$IKON" ]] && command -v git >/dev/null; then
  TMP=$(mktemp -d)
  REV=ee3cf47bcb05c3d99a0860b54254d2ff3d1d2c69
  if git -C "$TMP" init -q \
     && git -C "$TMP" fetch -q --depth 1 https://github.com/vinceliuice/Tela-circle-icon-theme "$REV" \
     && git -C "$TMP" checkout -q FETCH_HEAD; then
    bash "$TMP/install.sh" nord || echo "Pemasangan ikon nord gagal."
  else
    echo "Ikon nord gagal diunduh, dilewati."
  fi
fi

# ---------- simpan setelan lama (sekali saja), lalu terapkan ----------
LAMA="$DIR/setelan-lama.txt"
if gsettings list-schemas 2>/dev/null | grep -qx org.cinnamon.desktop.interface; then
  [[ -f "$LAMA" ]] || {
    echo "icon-theme $(gsettings get org.cinnamon.desktop.interface icon-theme)"
    echo "panels-autohide $(gsettings get org.cinnamon panels-autohide)"
  } > "$LAMA"
  if [[ -d "$IKON" ]]; then
    gsettings set org.cinnamon.desktop.interface icon-theme 'Tela-circle-nord'
  fi
  AH=$(gsettings get org.cinnamon panels-autohide)
  gsettings set org.cinnamon panels-autohide "${AH//false/true}"
fi

if [[ -n "${DISPLAY:-}" ]]; then
  "$DIR/mulai.sh"
fi
echo "Selesai."
