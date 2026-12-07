#!/usr/bin/env bash
# Ikon sistem di kanan dan tombol menu di desktop.
# Pakai:  bash scripts/tambahan.sh   (jalankan scripts/dock.sh dulu)
set -euo pipefail
DIR="$HOME/.local/share/dock-lengkung"
AUTO="$HOME/.config/autostart"
grep -q '__name__ == "__main__"' "$DIR/dock.py" 2>/dev/null || { echo "Jalankan scripts/dock.sh dulu." >&2; exit 1; }
mkdir -p "$AUTO"

cat > "$DIR/tambahan.py" <<'PY'
#!/usr/bin/python3 -I
import glob, importlib.util, math, os, subprocess, threading
import gi
gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0"); gi.require_version("Wnck", "3.0")
from gi.repository import Gtk, Gdk, Gio, GLib, Wnck
import cairo

DIR = os.path.expanduser("~/.local/share/dock-lengkung")
spec = importlib.util.spec_from_file_location("dock", os.path.join(DIR, "dock.py"))
dock = importlib.util.module_from_spec(spec); spec.loader.exec_module(dock)

JENIS = (Wnck.WindowType.NORMAL, Wnck.WindowType.DIALOG)

def jalankan(*perintah):
    try:
        return subprocess.Popen(perintah, start_new_session=True)
    except OSError as e:
        print(e, flush=True)
        return None

def baca(*perintah):
    try:
        return subprocess.run(perintah, capture_output=True, text=True, timeout=1,
                              env={**os.environ, "LC_ALL": "C"}).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""

def monitor():
    d = Gdk.Display.get_default()
    return (d.get_primary_monitor() or d.get_monitor(0)).get_geometry()

JEDA_TEPI = 0.1      # detik kursor di tepi sebelum dock muncul

class Rel(Gtk.Window):
    """Deretan ikon melengkung yang menempel di sisi kanan atau bawah layar."""
    def __init__(self, sisi, jarak):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.sisi, self.jarak = sisi, jarak
        self.geo = monitor(); self.s = self.geo.height / 768.0
        tebal = int(130 * self.s)
        if sisi == "kanan":
            self.w, self.h = tebal, self.geo.height
            self.ox, self.oy = self.geo.x + self.geo.width - tebal, self.geo.y
        else:
            self.w, self.h = self.geo.width, tebal
            self.ox, self.oy = self.geo.x, self.geo.y + self.geo.height - tebal
        self.items, self.mouse = [], None
        self.buka, self.target, self.animasi = 0.0, 0.0, False
        self.intip, self.di_tepi_sejak = False, None
        self.set_title("dock-" + sisi); self.set_decorated(False)
        self.set_type_hint(Gdk.WindowTypeHint.DOCK); self.set_keep_above(True)
        self.set_skip_taskbar_hint(True); self.set_skip_pager_hint(True)
        self.set_accept_focus(False); self.stick()
        vis = self.get_screen().get_rgba_visual()
        if vis:
            self.set_visual(vis)
        self.set_app_paintable(True)
        self.set_default_size(self.w, self.h)
        self.add_events(Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.LEAVE_NOTIFY_MASK
                        | Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.SCROLL_MASK)
        self.connect("draw", self.gambar)
        self.connect("motion-notify-event", self.gerak)
        self.connect("leave-notify-event", self.keluar)
        self.connect("button-press-event", self.tekan)
        self.connect("scroll-event", self.gulir)
        self.wnck = Wnck.Screen.get_default()
        GLib.timeout_add(100, self.periksa)

    # ---------- tata letak ----------
    def titik(self, sepanjang, dalam):
        """(posisi sepanjang tepi, jarak dari tepi) -> koordinat jendela."""
        if self.sisi == "kanan":
            return self.w - dalam, sepanjang
        return sepanjang, self.h - dalam

    def sumbu(self, x, y):
        return y if self.sisi == "kanan" else x

    def dasar(self):
        n = len(self.items)
        if not n:
            return []
        panjang = self.h if self.sisi == "kanan" else self.w
        jarak = self.jarak * self.s
        awal = panjang / 2 - jarak * (n - 1) / 2
        rentang = (540 if self.sisi == "kanan" else 700) * self.s
        mulai = panjang / 2 - rentang / 2
        out = []
        for i in range(n):
            a = awal + jarak * i
            t = min(1.0, max(0.0, (a - mulai) / rentang))
            out.append((a, (22 + 36 * math.sin(math.pi * t)) * self.s))
        return out

    def tata_letak(self):
        """(x, y, zoom) yang terlihat; dipakai untuk gambar dan klik."""
        out = []
        m = self.sumbu(*self.mouse) if self.mouse else None
        for a, c in self.dasar():
            dekat, dorong = 0.0, 0.0
            if m is not None:
                dekat = max(0.0, 1 - abs(m - a) / (60 * self.s))
                dorong = max(-1.0, min(1.0, (a - m) / (self.jarak * self.s))) * 14 * self.s
            x, y = self.titik(a + dorong, c + 14 * self.s * dekat)
            out.append((x, y, 1.0 + 0.6 * dekat))
        return out

    def terdekat(self, x, y):
        pos = self.tata_letak()
        if not pos:
            return None
        m = self.sumbu(x, y)
        return min(range(len(pos)), key=lambda k: abs(self.sumbu(pos[k][0], pos[k][1]) - m))

    def bentuk_input(self):
        reg = cairo.Region()
        if self.target == 1.0:
            for a, c in self.dasar():
                x1, y1 = self.titik(a - 30 * self.s, 0)
                x2, y2 = self.titik(a + 30 * self.s, c + 40 * self.s)
                reg.union(cairo.RectangleInt(int(min(x1, x2)), int(min(y1, y2)),
                                             int(abs(x2 - x1)), int(abs(y2 - y1))))
        self.input_shape_combine_region(reg)

    # ---------- gambar & animasi ----------
    def gambar(self, _w, cr):
        cr.set_operator(cairo.OPERATOR_SOURCE); cr.set_source_rgba(0, 0, 0, 0); cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        e = dock.halus(self.buka)
        for item, (x, y, zoom) in zip(self.items, self.tata_letak()):
            geser = (1 - e) * 90 * self.s
            if self.sisi == "kanan":
                x += geser
            else:
                y += geser
            self.lukis(cr, item, x, y, int(32 * self.s * zoom), e)
        return False

    def mulai_animasi(self):
        if not self.animasi:
            self.animasi = True
            GLib.timeout_add(16, self.langkah)

    def langkah(self):
        maju = 0.016 / dock.DURASI_DOCK
        self.buka = (min(self.target, self.buka + maju) if self.buka < self.target
                     else max(self.target, self.buka - maju))
        self.queue_draw()
        if self.buka == self.target:
            if self.target == 0.0:
                self.hide()
            self.animasi = False
            return False
        return True

    # ---------- tampil / sembunyi ----------
    def tersentuh(self):
        ws = self.wnck.get_active_workspace()
        r = 16 * self.s
        titik = [self.titik(a, c) for a, c in self.dasar()]
        for w in self.wnck.get_windows():
            if w.is_minimized() or w.get_window_type() not in JENIS:
                continue
            if (w.get_class_group_name() or "").lower() == "conky":
                continue
            if ws and not w.is_visible_on_workspace(ws):
                continue
            x, y, lebar, tinggi = w.get_geometry()
            for ix, iy in titik:
                ix += self.ox; iy += self.oy
                if x < ix + r and x + lebar > ix - r and y < iy + r and y + tinggi > iy - r:
                    return True
        return False

    def tahan_tampil(self):
        return False

    def perbarui(self):
        pass

    def periksa(self):
        self.perbarui()
        _s, mx, my = Gdk.Display.get_default().get_default_seat().get_pointer().get_position()
        if self.sisi == "kanan":
            dari_tepi = self.geo.x + self.geo.width - 1 - mx
        else:
            dari_tepi = self.geo.y + self.geo.height - 1 - my
        sekarang = GLib.get_monotonic_time() / 1e6
        # harus diam sebentar di tepi, supaya tidak muncul saat memakai scrollbar
        if dari_tepi <= 1:
            self.di_tepi_sejak = self.di_tepi_sejak or sekarang
            if sekarang - self.di_tepi_sejak >= JEDA_TEPI:
                self.intip = True
        else:
            self.di_tepi_sejak = None
            if dari_tepi > 90 * self.s:
                self.intip = False
        tampil = bool(self.items) and (self.intip or self.tahan_tampil()
                                    or not (dock.S["sembunyi_otomatis"] and self.tersentuh()))
        target = 1.0 if tampil else 0.0
        if target != self.target:
            self.target = target
            if tampil:
                self.show(); self.move(self.ox, self.oy)
            else:
                self.mouse = None
            self.mulai_animasi()
        if self.get_visible():
            self.bentuk_input(); self.queue_draw()
        return True

    def gerak(self, _w, ev):
        self.mouse = (ev.x, ev.y)
        i = self.terdekat(ev.x, ev.y)
        self.set_tooltip_text(self.keterangan(i) if i is not None else None)
        self.queue_draw()

    def keluar(self, *_):
        self.mouse = None
        self.queue_draw()

    def tekan(self, _w, ev):
        if ev.type == Gdk.EventType.BUTTON_PRESS and ev.button in (1, 3):
            self.mouse = (ev.x, ev.y)
            i = self.terdekat(ev.x, ev.y)
            if i is not None:
                self.klik(i, ev)

    def gulir(self, _w, ev):
        pass

class RelSistem(Rel):
    # nama, warna, perintah klik kiri
    DAFTAR = [("wifi", "#81a1c1", ("cinnamon-settings", "network")),
              ("bluetooth", "#b48ead", ("blueman-manager",)),
              ("suara", "#d08770", ("cinnamon-settings", "sound")),
              ("baterai", "#a3be8c", ("cinnamon-settings", "power")),
              ("pengaturan", "#88c0d0", ("cinnamon-settings",)),
              ("daya", "#bf616a", ("cinnamon-session-quit", "--power-off"))]

    def __init__(self):
        super().__init__("kanan", 42)
        self.dibuka = {}       # nama tombol -> (proses, waktu diluncurkan)
        bat = glob.glob("/sys/class/power_supply/BAT*")
        self.bat = bat[0] if bat else None
        self.items = [d for d in self.DAFTAR
                      if d[0] in dock.S["kanan_ikon"] and (d[0] != "baterai" or self.bat)]
        self.status, self.teks, self.gambar_ikon = {}, {}, {}
        self.sibuk = False
        self.segarkan()
        GLib.timeout_add_seconds(3, self.segarkan)

    def segarkan(self):
        # perintah sistem bisa lambat (apalagi nmcli), jadi dijalankan di luar alur tampilan
        if not self.sibuk:
            self.sibuk = True
            threading.Thread(target=self.kumpulkan, daemon=True).start()
        return True

    def kumpulkan(self):
        status, teks = {}, {}
        try:
            status = {
                "wifi": baca("nmcli", "radio", "wifi") != "disabled",
                "bluetooth": "Soft blocked: yes" not in baca("rfkill", "list", "bluetooth"),
                "suara": "yes" not in baca("pactl", "get-sink-mute", "@DEFAULT_SINK@"),
            }
            jaringan = baca("nmcli", "-t", "-f", "active,ssid", "dev", "wifi", "list", "--rescan", "no")
            aktif = [b.split(":", 1)[1] for b in jaringan.splitlines() if b.startswith("yes:")]
            teks["wifi"] = "Wi-Fi: %s\nKlik kanan: nyala/mati" % (aktif[0] if aktif else "tidak tersambung")
            teks["bluetooth"] = "Bluetooth: %s\nKlik kanan: nyala/mati" % ("nyala" if status["bluetooth"] else "mati")
            volume = baca("pactl", "get-sink-volume", "@DEFAULT_SINK@")
            persen = next((k for k in volume.split() if k.endswith("%")), "?")
            teks["suara"] = "Suara: %s\nGulir: volume, klik kanan: bisu" % persen
            if self.bat:
                try:
                    with open(os.path.join(self.bat, "capacity")) as f:
                        teks["baterai"] = "Baterai: %s%%" % f.read().strip()
                except OSError:
                    pass
        finally:
            GLib.idle_add(self.pakai, status, teks)

    def pakai(self, status, teks):
        self.status, self.teks, self.sibuk = status, teks, False
        if self.mouse:
            i = self.terdekat(*self.mouse)
            if i is not None:
                self.set_tooltip_text(self.keterangan(i))
        self.queue_draw()
        return False

    def nama_ikon(self, nama):
        aktif = self.status.get(nama, True)
        return {"wifi": "network-wireless-signal-excellent-symbolic" if aktif else "network-wireless-offline-symbolic",
                "bluetooth": "bluetooth-active-symbolic" if aktif else "bluetooth-disabled-symbolic",
                "suara": "audio-volume-high-symbolic" if aktif else "audio-volume-muted-symbolic",
                "baterai": "battery-full-symbolic", "pengaturan": "preferences-system-symbolic",
                "daya": "system-shutdown-symbolic"}[nama]

    def lukis(self, cr, item, x, y, px, alfa):
        nama, warna, _p = item
        c = Gdk.RGBA(); c.parse(warna if self.status.get(nama, True) else "#6b7080")
        cr.set_source_rgba(c.red, c.green, c.blue, alfa)
        cr.arc(x, y, px / 2, 0, 2 * math.pi); cr.fill()
        pb = self.muat_ikon(self.nama_ikon(nama), int(px * 0.55))
        if pb:
            Gdk.cairo_set_source_pixbuf(cr, pb, x - pb.get_width() / 2, y - pb.get_height() / 2)
            cr.paint_with_alpha(alfa)
        else:      # tema ikon tidak punya simbolnya: pakai huruf awal
            cr.set_source_rgba(1, 1, 1, alfa); cr.set_font_size(px * 0.5)
            huruf = nama[0].upper()
            u = cr.text_extents(huruf)
            cr.move_to(x - u.width / 2 - u.x_bearing, y - u.height / 2 - u.y_bearing); cr.show_text(huruf)

    def muat_ikon(self, nama, px):
        """Ikon simbolik putih; disimpan supaya tidak digambar ulang dari berkas tiap frame."""
        if (nama, px) not in self.gambar_ikon:
            info = Gtk.IconTheme.get_default().lookup_icon(nama, px, Gtk.IconLookupFlags.FORCE_SIZE)
            pb = None
            if info:
                putih = Gdk.RGBA(1, 1, 1, 1)
                try:
                    pb, _simbolik = info.load_symbolic(putih, putih, putih, putih)
                except GLib.Error:
                    pass
            self.gambar_ikon[(nama, px)] = pb
        return self.gambar_ikon[(nama, px)]

    def keterangan(self, i):
        # hanya membaca simpanan, supaya gerakan kursor tidak pernah menunggu
        nama = self.items[i][0]
        if nama == "daya":
            return "Matikan\nKlik kanan: logout"
        return self.teks.get(nama, {"wifi": "Wi-Fi", "bluetooth": "Bluetooth", "suara": "Suara",
                                    "baterai": "Baterai"}.get(nama, "Pengaturan"))

    def klik(self, i, ev):
        nama, _w, perintah = self.items[i]
        if ev.button == 1:
            self.buka_sekali(nama, perintah, ev.time)
            return
        if nama == "wifi":
            jalankan("nmcli", "radio", "wifi", "off" if self.status.get(nama) else "on")
        elif nama == "bluetooth":
            jalankan("rfkill", "toggle", "bluetooth")
        elif nama == "suara":
            jalankan("pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle")
        elif nama == "daya":
            self.buka_sekali("logout", ("cinnamon-session-quit", "--logout"), ev.time)
        GLib.timeout_add(500, lambda: self.segarkan() and False)

    def buka_sekali(self, nama, perintah, waktu):
        """Satu jendela per tombol: kalau masih terbuka, tampilkan saja yang sudah ada."""
        sekarang = GLib.get_monotonic_time() / 1e6
        proses, sejak = self.dibuka.get(nama, (None, -60.0))
        jalan = proses is not None and proses.poll() is None
        if jalan:
            for w in self.wnck.get_windows():
                try:     # satu sesi = dibuka oleh klik tadi, termasuk lewat skrip pembungkus
                    milik = w.get_pid() > 0 and os.getsid(w.get_pid()) == proses.pid
                except OSError:
                    milik = False
                if milik:
                    w.activate(waktu)
                    return
        # klik beruntun, atau jendelanya belum sempat muncul
        if sekarang - sejak < (10.0 if jalan else dock.JEDA_BUKA):
            return
        self.dibuka[nama] = (jalankan(*perintah), sekarang)

    def gulir(self, _w, ev):
        i = self.terdekat(ev.x, ev.y)
        if i is None or self.items[i][0] != "suara":
            return
        if ev.direction == Gdk.ScrollDirection.UP:
            v = baca("pactl", "get-sink-volume", "@DEFAULT_SINK@")
            persen = next((int(k[:-1]) for k in v.split() if k.endswith("%")), 100)
            if persen < 100:
                jalankan("pactl", "set-sink-volume", "@DEFAULT_SINK@", "%d%%" % min(100, persen + 5))
        elif ev.direction == Gdk.ScrollDirection.DOWN:
            jalankan("pactl", "set-sink-volume", "@DEFAULT_SINK@", "-5%")
        GLib.timeout_add(150, lambda: self.segarkan() and False)

KABUT_MENU = dock.S["kabut_menu"]              # kepekatan latar menu (1.0 = pekat)
BURAM_PENGATURAN = dock.S["buram_pengaturan"]  # kepekatan jendela System Settings

CSS_MENU = ("""
window#dock-menu { background-color: rgba(30, 34, 46, %.2f); background-image: none; }
#dock-menu box, #dock-menu scrolledwindow, #dock-menu viewport, #dock-menu list, #dock-menu row {
    background-color: transparent; background-image: none; }
#dock-menu row:hover { background-color: rgba(255, 255, 255, 0.10); }
#dock-menu row:selected { background-color: rgba(255, 255, 255, 0.20); }
#dock-menu label { color: #eceff4; }
#dock-menu entry { background-color: rgba(0, 0, 0, 0.35); background-image: none; color: #eceff4; }
#dock-menu button { background-color: rgba(255, 255, 255, 0.10); background-image: none; }
#dock-menu button:hover { background-color: rgba(255, 255, 255, 0.22); }
""" % KABUT_MENU).encode()

class Tembus:
    """Membuat jendela System Settings sedikit transparan."""
    def __init__(self):
        self.sudah = set()
        self.wnck = Wnck.Screen.get_default()
        GLib.timeout_add(300, self.periksa)

    def periksa(self):
        ada = set()
        for w in self.wnck.get_windows():
            kelas = "%s %s" % (w.get_class_group_name() or "", w.get_class_instance_name() or "")
            if "cinnamon-settings" not in kelas.lower() or w.get_window_type() not in JENIS:
                continue
            xid = w.get_xid()
            ada.add(xid)
            if xid not in self.sudah:
                jalankan("xprop", "-id", hex(xid), "-f", "_NET_WM_WINDOW_OPACITY", "32c",
                         "-set", "_NET_WM_WINDOW_OPACITY", str(int(BURAM_PENGATURAN * 0xffffffff)))
        self.sudah = ada
        return True

class Menu(Gtk.Window):
    """Menu aplikasi kecil yang muncul di dekat tombol."""
    def __init__(self, selesai):
        super().__init__(title="menu-desktop")
        self.selesai = selesai
        self.set_name("dock-menu"); self.set_decorated(False)
        self.set_skip_taskbar_hint(True); self.set_skip_pager_hint(True)
        self.set_default_size(320, 440)
        vis = self.get_screen().get_rgba_visual()
        if vis:      # perlu agar latarnya bisa tembus pandang
            self.set_visual(vis)
        css = Gtk.CssProvider(); css.load_from_data(CSS_MENU)
        self.css = css
        Gtk.StyleContext.add_provider_for_screen(self.get_screen(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.connect("destroy", lambda *_: Gtk.StyleContext.remove_provider_for_screen(self.get_screen(), self.css))
        kotak = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, border_width=10)
        self.add(kotak)
        self.cari = Gtk.SearchEntry(placeholder_text="Cari aplikasi…")
        kotak.add(self.cari)
        self.daftar = Gtk.ListBox()
        gulir = Gtk.ScrolledWindow(vexpand=True); gulir.add(self.daftar)
        kotak.pack_start(gulir, True, True, 0)
        for a in sorted(Gio.AppInfo.get_all(), key=lambda a: a.get_name().lower()):
            # Terminal bawaan ditandai "hanya GNOME/Unity", jadi disertakan manual
            if not (a.should_show() or a.get_id() == "org.gnome.Terminal.desktop"):
                continue
            baris = Gtk.ListBoxRow(); baris.info = a
            isi = Gtk.Box(spacing=8, border_width=3)
            ikon = a.get_icon()
            if ikon:
                g = Gtk.Image.new_from_gicon(ikon, Gtk.IconSize.LARGE_TOOLBAR); g.set_pixel_size(24)
                isi.add(g)
            isi.add(Gtk.Label(label=a.get_name(), xalign=0))
            baris.add(isi); self.daftar.add(baris)
        self.daftar.set_filter_func(lambda r: self.cari.get_text().lower() in r.info.get_name().lower())
        self.daftar.connect("row-activated", lambda _l, r: self.buka(r.info))
        self.cari.connect("search-changed", lambda *_: self.daftar.invalidate_filter())
        self.cari.connect("activate", self.buka_pertama)
        bawah = Gtk.Box(spacing=4, homogeneous=True)
        for nama, perintah in (("Pengaturan", ("cinnamon-settings",)), ("Kunci", ("cinnamon-screensaver-command", "-l")),
                               ("Logout", ("cinnamon-session-quit", "--logout")),
                               ("Matikan", ("cinnamon-session-quit", "--power-off"))):
            b = Gtk.Button(label=nama)
            b.connect("clicked", lambda _b, p=perintah: (jalankan(*p), self.selesai()))
            bawah.add(b)
        kotak.add(bawah)
        self.connect("focus-out-event", lambda *_: GLib.idle_add(self.selesai) and False)
        self.connect("key-press-event", lambda _w, e: e.keyval == Gdk.KEY_Escape and (self.selesai() or True))

    def buka(self, info):
        info.launch([], None)
        self.selesai()

    def buka_pertama(self, *_):
        teks = self.cari.get_text().lower()
        for r in self.daftar.get_children():
            if teks in r.info.get_name().lower():
                self.buka(r.info)
                return

class TombolMenu(Gtk.Window):
    """Tombol menu di desktop; bisa digeser ke mana saja."""
    POSISI = os.path.join(DIR, "menu-posisi.txt")

    def __init__(self):
        super().__init__(title="tombol-menu")
        self.geo = monitor(); self.px = int(44 * self.geo.height / 768)
        self.menu, self.awal, self.digeser = None, None, False
        self.set_decorated(False); self.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.set_keep_below(True); self.set_accept_focus(False); self.stick()
        self.set_skip_taskbar_hint(True); self.set_skip_pager_hint(True)
        vis = self.get_screen().get_rgba_visual()
        if vis:
            self.set_visual(vis)
        self.set_app_paintable(True); self.set_default_size(self.px, self.px)
        self.set_tooltip_text("Menu (geser untuk memindahkan)")
        self.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.BUTTON_RELEASE_MASK
                        | Gdk.EventMask.BUTTON1_MOTION_MASK)
        self.connect("draw", self.gambar)
        self.connect("button-press-event", self.tekan)
        self.connect("motion-notify-event", self.geser)
        self.connect("button-release-event", self.lepas)
        try:
            with open(self.POSISI) as f:
                self.x, self.y = (int(v) for v in f.read().split())
        except (OSError, ValueError):
            self.x, self.y = self.geo.x + 24, self.geo.y + self.geo.height - self.px - 24
        self.jepit()
        self.show(); self.move(self.x, self.y)
        self.get_window().set_keep_below(True)

    def jepit(self):
        self.x = max(self.geo.x, min(self.x, self.geo.x + self.geo.width - self.px))
        self.y = max(self.geo.y, min(self.y, self.geo.y + self.geo.height - self.px))

    def gambar(self, _w, cr):
        cr.set_operator(cairo.OPERATOR_SOURCE); cr.set_source_rgba(0, 0, 0, 0); cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        r = self.px / 2
        cr.set_source_rgba(0.18, 0.20, 0.25, 0.9); cr.arc(r, r, r, 0, 2 * math.pi); cr.fill()
        tema = Gtk.IconTheme.get_default()
        for nama in ("linuxmint-logo", "linuxmint-logo-ring", "start-here"):
            try:
                pb = tema.load_icon(nama, int(self.px * 0.7), Gtk.IconLookupFlags.FORCE_SIZE)
            except GLib.Error:
                continue
            if pb:
                Gdk.cairo_set_source_pixbuf(cr, pb, r - pb.get_width() / 2, r - pb.get_height() / 2)
                cr.paint()
                return False
        # cadangan bila tema ikon tidak punya logo: kotak-kotak kecil
        cr.set_source_rgba(0.5, 0.78, 0.94, 1)
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                cr.arc(r + i * r * 0.36, r + j * r * 0.36, r * 0.1, 0, 2 * math.pi); cr.fill()
        return False

    def tekan(self, _w, ev):
        if ev.type == Gdk.EventType.BUTTON_PRESS and ev.button == 1:
            self.awal, self.digeser = (ev.x_root, ev.y_root, self.x, self.y), False

    def geser(self, _w, ev):
        if not self.awal:
            return
        mx, my, x, y = self.awal
        if abs(ev.x_root - mx) + abs(ev.y_root - my) > 6:
            self.digeser = True
        if self.digeser:
            self.x, self.y = int(x + ev.x_root - mx), int(y + ev.y_root - my)
            self.jepit(); self.move(self.x, self.y)

    def lepas(self, _w, ev):
        if not self.awal:
            return
        self.awal = None
        if self.digeser:
            with open(self.POSISI, "w") as f:
                f.write("%d %d\n" % (self.x, self.y))
        elif self.menu:
            self.tutup_menu()
        else:
            self.buka_menu(ev.time)

    def buka_menu(self, waktu):
        self.menu = Menu(self.tutup_menu)
        self.menu.get_child().show_all()
        minimum, _alami = self.menu.get_preferred_size()
        self.letakkan_menu(max(320, minimum.width), max(440, minimum.height))
        # hitung ulang dengan ukuran asli begitu jendelanya jadi
        self.menu.connect("size-allocate", lambda _w, a: self.letakkan_menu(a.width, a.height))
        self.menu.show_all()
        self.menu.present_with_time(waktu)
        self.menu.cari.grab_focus()

    def letakkan_menu(self, lebar, tinggi):
        """Menu rata tengah terhadap tombol: di bawahnya bila tombol di paruh atas, selain itu di atasnya."""
        if not self.menu:
            return
        g, celah = self.geo, 8
        x = self.x + self.px // 2 - lebar // 2
        if self.y + self.px / 2 < g.y + g.height / 2:
            y = self.y + self.px + celah
        else:
            y = self.y - tinggi - celah
        x = max(g.x, min(x, g.x + g.width - lebar))
        y = max(g.y, min(y, g.y + g.height - tinggi))
        self.menu.move(x, y)

    def tutup_menu(self):
        if self.menu:
            m, self.menu = self.menu, None
            m.destroy()
        return False

if __name__ == "__main__":
    css = Gtk.CssProvider()
    css.load_from_data(dock.CSS_POPUP + b"""
#dock-menu { border: 1px solid #4c566a; }
#dock-menu button { border: none; box-shadow: none; }
""")
    Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), css,
                                             Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    bagian = [Tembus()]
    if dock.S["kanan_aktif"]:
        bagian.append(RelSistem())
    if dock.S["menu_aktif"]:
        bagian.append(TombolMenu())
    Gtk.main()
PY

cat > "$AUTO/dock-tambahan.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Dock Tambahan
Exec=/usr/bin/python3 -I "$DIR/tambahan.py"
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=4
EOF

pkill -f "$DIR/tambahan.py" || true
if [[ -n "${DISPLAY:-}" ]]; then
  nohup /usr/bin/python3 -I "$DIR/tambahan.py" >"$DIR/tambahan.log" 2>&1 &
fi
echo "Selesai."
