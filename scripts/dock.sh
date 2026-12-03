#!/usr/bin/env bash
# Dock melengkung (Linux Mint Cinnamon, sesi X11).
# Pakai:  bash scripts/dock.sh
# sudo hanya dipakai kalau pustaka GTK/Wnck belum terpasang.
set -euo pipefail
DIR="$HOME/.local/share/dock-lengkung"
AUTO="$HOME/.config/autostart"

if ! /usr/bin/python3 -I -c 'import gi, cairo; gi.require_version("Wnck","3.0"); from gi.repository import Wnck' 2>/dev/null; then
  sudo apt update
  sudo apt install -y python3-gi python3-gi-cairo gir1.2-gtk-3.0 gir1.2-wnck-3.0
fi
mkdir -p "$DIR" "$AUTO"

cat > "$DIR/dock.py" <<'PY'
#!/usr/bin/python3 -I
import math, os
import gi
gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0"); gi.require_version("Wnck", "3.0")
from gi.repository import Gtk, Gdk, Gio, GLib, Wnck
import cairo

DAFTAR = os.path.expanduser("~/.local/share/dock-lengkung/aplikasi.txt")

def baca_aplikasi():
    apps = []
    with open(DAFTAR) as f:
        for baris in f:
            p = baris.strip()
            if not p or p.startswith("#"):
                continue
            try:
                info = (Gio.DesktopAppInfo.new_from_filename(p) if p.startswith("/")
                        else Gio.DesktopAppInfo.new(p))
            except TypeError:
                info = None
            if info:
                apps.append(info)
    return apps[:18]

DURASI_DOCK = 0.28     # detik, animasi buka/tutup dock
def halus(t):          # ease-out cubic
    return 1 - (1 - t) ** 3

class Dock(Gtk.Window):
    def __init__(self):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.apps = baca_aplikasi()
        mon = Gdk.Display.get_default().get_primary_monitor() or Gdk.Display.get_default().get_monitor(0)
        self.geo = mon.get_geometry()
        self.s = self.geo.height / 768.0
        self.w = int(130 * self.s)
        self.h = self.geo.height
        self.mouse = None
        self.intip = False
        self.ikon = {}
        self.buka = 1.0        # 0 = tersembunyi, 1 = tampil penuh
        self.target = 1.0
        self.jalan = set()     # indeks aplikasi yang sedang berjalan
        self.animasi = False
        self.terakhir = 0.0
        self.set_title("dock-lengkung")
        self.set_decorated(False)
        self.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.set_keep_above(True)
        self.set_skip_taskbar_hint(True); self.set_skip_pager_hint(True)
        self.set_accept_focus(False)
        self.stick()
        vis = self.get_screen().get_rgba_visual()
        if vis:
            self.set_visual(vis)
        self.set_app_paintable(True)
        self.set_default_size(self.w, self.h)
        self.move(self.geo.x, self.geo.y)
        self.add_events(Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.LEAVE_NOTIFY_MASK
                        | Gdk.EventMask.BUTTON_PRESS_MASK)
        self.connect("draw", self.gambar)
        self.connect("motion-notify-event", self.gerak)
        self.connect("leave-notify-event", self.keluar)
        self.connect("button-press-event", self.klik)
        self.connect("realize", lambda *_: self.bentuk_input())
        self.wnck = Wnck.Screen.get_default()
        GLib.timeout_add(200, self.periksa)

    def posisi(self):
        """Titik tengah tiap ikon, mengikuti lengkungan yang sama dengan kolom tanggal."""
        n = len(self.apps)
        if n == 0:
            return []
        jarak = min(36.0, 540.0 / max(n - 1, 1))
        atas = 383 - jarak * (n - 1) / 2
        out = []
        for i in range(n):
            y = atas + jarak * i
            # lengkungan dihitung dari tinggi kolom tanggal (113..653), bukan dari jumlah ikon
            t = (y - 113) / 540
            out.append(((20 + 40 * math.sin(math.pi * t)) * self.s, y * self.s))
        return out

    def bentuk_input(self):
        # hanya area ikon yang menangkap klik, sisanya tembus ke desktop
        reg = cairo.Region()
        r = int(22 * self.s)
        for x, y in self.posisi():
            reg.union(cairo.RectangleInt(max(int(x) - r, 0), max(int(y) - r, 0), 2 * r, 2 * r))
        self.input_shape_combine_region(reg)

    def jendela_milik(self, info):
        kunci = {os.path.basename(info.get_filename() or "")[:-8].lower()}
        if info.get_startup_wm_class():
            kunci.add(info.get_startup_wm_class().lower())
        exe = os.path.basename(info.get_executable() or "").lower()
        if exe and exe not in ("env", "flatpak", "sh", "bash", "python3"):
            kunci.add(exe)
        out = []
        for w in self.wnck.get_windows():
            nama = {(w.get_class_group_name() or "").lower(), (w.get_class_instance_name() or "").lower()}
            if nama & kunci:
                out.append(w)
        return out

    def gambar(self, _w, cr):
        cr.set_operator(cairo.OPERATOR_SOURCE); cr.set_source_rgba(0, 0, 0, 0); cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        dasar = 32 * self.s
        n = max(len(self.apps), 1)
        for i, (info, (x, y)) in enumerate(zip(self.apps, self.posisi())):
            # tiap ikon menyusul sedikit supaya gerakannya mengalir
            jeda = 0.25 * i / n
            e = halus(min(1.0, max(0.0, (self.buka - jeda) / (1 - 0.25))))
            if e <= 0:
                continue
            zoom = 1.0
            if self.mouse:
                zoom += 0.6 * max(0.0, 1 - abs(self.mouse[1] - y) / (60 * self.s))
            px = int(dasar * zoom)
            geser = -(x + 40 * self.s) * (1 - e)
            xx = x + geser
            pb = self.muat(info, px)
            if pb:
                Gdk.cairo_set_source_pixbuf(cr, pb, xx - pb.get_width() / 2, y - pb.get_height() / 2)
                cr.paint_with_alpha(e)
            else:
                cr.set_source_rgba(0.5, 0.65, 0.8, e); cr.arc(xx, y, px / 2, 0, 2 * math.pi); cr.fill()
            if i in self.jalan:
                cr.set_source_rgba(0.5, 0.78, 0.94, e)
                cr.arc(xx - px / 2 - 4 * self.s, y, 2 * self.s, 0, 2 * math.pi); cr.fill()
        return False

    def muat(self, info, px):
        kunci = (info.get_filename(), px)
        gicon = info.get_icon()
        if kunci not in self.ikon and gicon:
            data = Gtk.IconTheme.get_default().lookup_by_gicon(gicon, px, Gtk.IconLookupFlags.FORCE_SIZE)
            try:
                self.ikon[kunci] = data.load_icon() if data else None
            except GLib.Error:
                self.ikon[kunci] = None
        return self.ikon.get(kunci)

    def mulai_animasi(self):
        if not self.animasi:
            self.animasi = True
            self.terakhir = GLib.get_monotonic_time() / 1e6
            GLib.timeout_add(16, self.langkah)

    def langkah(self):
        sekarang = GLib.get_monotonic_time() / 1e6
        dt, self.terakhir = sekarang - self.terakhir, sekarang
        maju = dt / DURASI_DOCK
        if self.buka < self.target:
            self.buka = min(self.target, self.buka + maju)
        elif self.buka > self.target:
            self.buka = max(self.target, self.buka - maju)
        self.queue_draw()
        if self.buka == self.target:
            if self.target == 0.0:
                self.hide()
            self.animasi = False
            return False
        return True

    def terdekat(self, ey):
        pos = self.posisi()
        if not pos:
            return None
        i = min(range(len(pos)), key=lambda k: abs(pos[k][1] - ey))
        return self.apps[i]

    def gerak(self, _w, ev):
        self.mouse = (ev.x, ev.y)
        info = self.terdekat(ev.y)
        self.set_tooltip_text(info.get_name() if info else None)
        self.queue_draw()

    def keluar(self, *_):
        self.mouse = None
        self.queue_draw()

    def klik(self, _w, ev):
        info = self.terdekat(ev.y)
        if not info or ev.button not in (1, 2):
            return
        x, y = self.posisi()[self.apps.index(info)]
        jendela = self.jendela_milik(info)
        for w in jendela:      # arah animasi minimize ke ikon (bila didukung window manager)
            w.set_icon_geometry(int(self.geo.x + x - 16), int(self.geo.y + y - 16), 32, 32)
        if ev.button == 1 and jendela:
            aktif = self.wnck.get_active_window()
            tujuan = jendela[0]
            if aktif in jendela:
                tujuan = jendela[(jendela.index(aktif) + 1) % len(jendela)]
            tujuan.activate(ev.time)
        else:
            info.launch([], None)

    def tertutup(self):
        ws = self.wnck.get_active_workspace()
        for w in self.wnck.get_windows():
            if w.is_minimized() or w.get_window_type() not in (Wnck.WindowType.NORMAL, Wnck.WindowType.DIALOG):
                continue
            # Conky adalah widget desktop, bukan aplikasi
            if (w.get_class_group_name() or "").lower() == "conky":
                continue
            if ws and not w.is_visible_on_workspace(ws):
                continue
            x, y, lebar, tinggi = w.get_geometry()
            # sembunyi hanya kalau jendela benar-benar menyentuh salah satu ikon
            r = 16 * self.s
            for ix, iy in self.posisi():
                ix += self.geo.x; iy += self.geo.y
                if x < ix + r and x + lebar > ix - r and y < iy + r and y + tinggi > iy - r:
                    return True
        return False

    def periksa(self):
        # sembunyi bila ikon tersentuh jendela; bisa diintip dengan mendorong mouse ke tepi kiri
        seat = Gdk.Display.get_default().get_default_seat()
        _s, mx, my = seat.get_pointer().get_position()
        di_tepi = mx <= self.geo.x + 1 and self.geo.y <= my < self.geo.y + self.h
        if di_tepi:
            self.intip = True
        elif mx >= self.geo.x + 90 * self.s:
            self.intip = False
        tampil = self.intip or not self.tertutup()
        self.jalan = {i for i, info in enumerate(self.apps) if self.jendela_milik(info)}
        target = 1.0 if tampil else 0.0
        if target != self.target:
            self.target = target
            if tampil:
                if not self.get_visible():
                    self.show(); self.move(self.geo.x, self.geo.y)
                self.bentuk_input()
            else:
                # selagi meluncur keluar, klik langsung tembus ke aplikasi
                self.mouse = None
                self.input_shape_combine_region(cairo.Region())
            self.mulai_animasi()
        else:
            self.queue_draw()
        return True

d = Dock()
d.show()
Gtk.main()
PY

# ---------- daftar aplikasi: ambil dari Plank, kalau kosong pakai bawaan ----------
if [[ ! -s "$DIR/aplikasi.txt" ]]; then
  {
    echo "# Satu file .desktop per baris, urut dari atas. Maksimal 18."
    shopt -s nullglob
    for f in "$HOME"/.config/plank/dock1/launchers/*.dockitem; do
      sed -n 's|^Launcher=file://||p' "$f" | sed 's/%20/ /g'
    done
  } > "$DIR/aplikasi.txt"
  if [[ $(grep -vc '^#' "$DIR/aplikasi.txt") -eq 0 ]]; then
    printf '%s\n' firefox.desktop thunderbird.desktop nemo.desktop org.gnome.Terminal.desktop \
      org.x.editor.desktop code.desktop spotify.desktop mintinstall.desktop cinnamon-settings.desktop \
      >> "$DIR/aplikasi.txt"
  fi
fi

# ---------- matikan Plank bila ada, lalu autostart dock ----------
rm -f -- "$HOME/.config/autostart/plank.desktop"
pkill -x plank || true
cat > "$AUTO/dock-lengkung.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Dock Lengkung
Exec=/usr/bin/python3 -I "$DIR/dock.py"
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=3
EOF

pkill -f "$DIR/dock.py" || true
if [[ -n "${DISPLAY:-}" ]]; then
  nohup /usr/bin/python3 -I "$DIR/dock.py" >"$DIR/dock.log" 2>&1 &
fi
echo "Selesai. Daftar ikon: $DIR/aplikasi.txt"
