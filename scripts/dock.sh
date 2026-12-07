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
import json, math, os
import gi
gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0"); gi.require_version("Wnck", "3.0"); gi.require_version("GdkX11", "3.0")
from gi.repository import Gtk, Gdk, GdkX11, Gio, GLib, Pango, Wnck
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

# nilai bawaan; yang diubah lewat "Atur Tampilan" tersimpan di setelan.json
BERKAS_SETELAN = os.path.expanduser("~/.local/share/dock-lengkung/setelan.json")
BAWAAN = {"durasi_dock": 0.28, "perbesar": 0.6, "maju": 14, "renggang": 18, "popup_aktif": True,
          "jeda_popup": 0.35, "aplikasi_lain": True, "sembunyi_otomatis": True,
          "kanan_aktif": True, "kanan_ikon": ["wifi", "bluetooth", "suara", "baterai", "pengaturan", "daya"],
          "menu_aktif": True, "kabut_menu": 0.72, "buram_pengaturan": 0.92}
RENTANG = {"durasi_dock": (0.05, 1.0), "perbesar": (0.0, 1.0), "maju": (0, 30), "renggang": (0, 30),
           "jeda_popup": (0.1, 1.5), "kabut_menu": (0.3, 1.0), "buram_pengaturan": (0.7, 1.0)}

def muat_setelan():
    hasil = dict(BAWAAN)
    try:
        with open(BERKAS_SETELAN) as f:
            isi = json.load(f)
    except (OSError, ValueError):
        return hasil
    if not isinstance(isi, dict):
        return hasil
    for kunci, bawaan in BAWAAN.items():
        v = isi.get(kunci, bawaan)
        if kunci in RENTANG:      # angka: jepit ke rentang aman
            if isinstance(v, (int, float)) and not isinstance(v, bool):
                hasil[kunci] = min(RENTANG[kunci][1], max(RENTANG[kunci][0], v))
        elif isinstance(v, type(bawaan)):
            hasil[kunci] = v
    return hasil

S = muat_setelan()
DURASI_DOCK = S["durasi_dock"]     # detik, animasi buka/tutup dock
PERBESAR = S["perbesar"]     # tambahan ukuran ikon yang disorot
MAJU = S["maju"]             # seberapa jauh ikon yang disorot maju ke kanan
RENGGANG = S["renggang"]     # jarak tambahan ke ikon di atas dan di bawahnya
JEDA_BUKA = 3.0        # detik, klik ulang pada aplikasi yang sedang dibuka diabaikan
JEDA_POPUP = S["jeda_popup"] # detik kursor diam di ikon sebelum pop-up muncul
JEDA_TUTUP = 0.30      # detik tenggang sebelum pop-up ditutup

CSS_POPUP = b"""
#dock-popup { background-color: #2e3440; border: 1px solid #4c566a; }
#dock-popup label { color: #eceff4; }
#dock-popup button { background: none; border: none; box-shadow: none; padding: 4px; color: #eceff4; }
#dock-popup button:hover { background-color: #434c5e; }
#dock-popup button.tutup:hover { background-color: #ff5f57; }
"""

CUPLIKAN = {}          # xid -> cuplikan terakhir (dipakai saat jendela di-minimize)

def cuplikan(w, lebar=190, tinggi=115):
    xid = w.get_xid()
    if not w.is_minimized():
        layar = Gdk.Display.get_default()
        pb = None
        Gdk.error_trap_push()
        asing = GdkX11.X11Window.foreign_new_for_display(layar, xid)
        if asing:
            pb = Gdk.pixbuf_get_from_window(asing, 0, 0, asing.get_width(), asing.get_height())
        Gdk.flush()
        if not Gdk.error_trap_pop() and pb:
            k = min(lebar / pb.get_width(), tinggi / pb.get_height())
            CUPLIKAN[xid] = pb.scale_simple(max(1, int(pb.get_width() * k)),
                                            max(1, int(pb.get_height() * k)), 2)  # bilinear
    return CUPLIKAN.get(xid)

def cari_jendela(xids):
    """Ambil ulang objek Wnck saat dibutuhkan; menyimpannya bisa membuat proses crash."""
    ada = {w.get_xid(): w for w in Wnck.Screen.get_default().get_windows()}
    return [ada[x] for x in xids if x in ada]

def aksi_jendela(xid, aksi):
    for w in cari_jendela((xid,)):
        getattr(w, aksi)(Gtk.get_current_event_time())

class Popup(Gtk.Window):
    """Daftar jendela yang berjalan milik satu aplikasi."""
    def __init__(self, jendela, ikon, selesai):
        super().__init__(type=Gtk.WindowType.POPUP)
        self.set_name("dock-popup")
        baris = Gtk.Box(spacing=6, border_width=8)
        self.add(baris)
        for w in jendela[:5]:
            kartu = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            atas = Gtk.Box(spacing=4)
            judul = Gtk.Label(label=w.get_name(), xalign=0, max_width_chars=20,
                              ellipsize=Pango.EllipsizeMode.END)
            tutup = Gtk.Button(label="\u00d7")
            tutup.get_style_context().add_class("tutup")
            tutup.connect("clicked", lambda _b, x=w.get_xid(): (aksi_jendela(x, "close"), selesai()))
            atas.pack_start(judul, True, True, 0); atas.pack_end(tutup, False, False, 0)
            gambar = cuplikan(w) or ikon
            isi = Gtk.Image.new_from_pixbuf(gambar) if gambar else Gtk.Image()
            isi.set_size_request(190, 115)
            pilih = Gtk.Button()
            pilih.add(isi)
            pilih.connect("clicked", lambda _b, x=w.get_xid(): (aksi_jendela(x, "activate"), selesai()))
            kartu.add(atas); kartu.add(pilih)
            baris.add(kartu)

    def berisi(self, mx, my):
        x, y = self.get_position()
        lebar, tinggi = self.get_size()
        return x <= mx < x + lebar and y <= my < y + tinggi

def halus(t):          # ease-out cubic
    return 1 - (1 - t) ** 3

def kunci_kelas(w):
    return (w.get_class_group_name() or str(w.get_xid())).lower()

def jendela_aplikasi(w):
    """Jendela aplikasi biasa (bukan widget desktop, dock, atau dialog tersembunyi)."""
    return (w.get_window_type() in (Wnck.WindowType.NORMAL, Wnck.WindowType.DIALOG)
            and not w.is_skip_tasklist() and kunci_kelas(w) != "conky")

class Berjalan:
    """Aplikasi yang sedang terbuka tetapi tidak ada di daftar tetap."""
    def __init__(self, kunci, w):
        self.kunci = kunci
        self.nama = w.get_class_group_name() or w.get_name()
        self.pixbuf = w.get_icon()      # objek jendela sengaja tidak disimpan

    def get_name(self):
        return self.nama

    def get_filename(self):
        return "jalan:" + self.kunci

class Dock(Gtk.Window):
    def __init__(self):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.tetap = baca_aplikasi()
        self.apps = list(self.tetap)    # tetap + aplikasi lain yang sedang berjalan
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
        self.dibuka = {}       # file .desktop -> waktu terakhir diluncurkan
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
        self.popup = None
        self.popup_ikon = None     # indeks ikon pemilik pop-up
        self.popup_isi = ()        # xid jendela yang sedang ditampilkan
        self.menunggu = None       # (indeks, sejak kapan)
        self.ditinggal = None      # sejak kapan kursor pergi
        self.menu_klik = None      # menu klik kanan yang sedang terbuka
        css = Gtk.CssProvider(); css.load_from_data(CSS_POPUP)
        Gtk.StyleContext.add_provider_for_screen(self.get_screen(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        GLib.timeout_add(100, self.pantau_popup)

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

    def tata_letak(self):
        """Posisi yang terlihat: (x, y, zoom) tiap ikon. Dipakai untuk gambar DAN klik."""
        dasar = self.posisi()
        if not self.mouse:
            return [(x, y, 1.0) for x, y in dasar]
        my = self.mouse[1]
        jarak = (dasar[1][1] - dasar[0][1]) if len(dasar) > 1 else 36 * self.s
        out = []
        for x, y in dasar:
            dekat = max(0.0, 1 - abs(my - y) / (60 * self.s))
            # tetangga didorong menjauhi kursor; urutan ikon terdekat tidak berubah
            dorong = max(-1.0, min(1.0, (y - my) / jarak)) * RENGGANG * self.s
            out.append((x + MAJU * self.s * dekat, y + dorong, 1.0 + PERBESAR * dekat))
        return out

    def bentuk_input(self):
        # hanya area ikon yang menangkap klik, sisanya tembus ke desktop
        reg = cairo.Region()
        # kotaknya bersambung dan mencakup ruang gerak ikon saat disorot
        atas, samping = int(40 * self.s), int(26 * self.s)
        for x, y in self.posisi():
            kiri = max(int(x) - samping, 0)
            lebar = int(x + (MAJU + 28) * self.s) - kiri
            reg.union(cairo.RectangleInt(kiri, max(int(y) - atas, 0), lebar, 2 * atas))
        self.input_shape_combine_region(reg)

    def segarkan_aplikasi(self):
        """Tambahkan aplikasi berjalan di luar daftar ke ujung bawah dock."""
        if not S["aplikasi_lain"]:
            return
        dikenal = {w.get_xid() for info in self.tetap for w in self.jendela_milik(info)}
        grup = {}
        for w in self.wnck.get_windows():
            if w.get_xid() not in dikenal and jendela_aplikasi(w):
                grup.setdefault(kunci_kelas(w), w)
        lama = {a.kunci: a for a in self.apps[len(self.tetap):]}
        # urutan lama dipertahankan, yang baru masuk paling bawah
        urut = [k for k in lama if k in grup] + [k for k in grup if k not in lama]
        urut = urut[:max(0, 24 - len(self.tetap))]
        if urut != list(lama):
            self.tutup_popup()
            self.apps = self.tetap + [lama.get(k) or Berjalan(k, grup[k]) for k in urut]
            if self.target == 1.0:
                self.bentuk_input()
            self.queue_draw()

    def jendela_milik(self, info):
        if isinstance(info, Berjalan):
            return [w for w in self.wnck.get_windows() if jendela_aplikasi(w) and kunci_kelas(w) == info.kunci]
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
        for i, (info, (x, y, zoom)) in enumerate(zip(self.apps, self.tata_letak())):
            # tiap ikon menyusul sedikit supaya gerakannya mengalir
            jeda = 0.25 * i / n
            e = halus(min(1.0, max(0.0, (self.buka - jeda) / (1 - 0.25))))
            if e <= 0:
                continue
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
        if isinstance(info, Berjalan):
            if kunci not in self.ikon and info.pixbuf:
                self.ikon[kunci] = info.pixbuf.scale_simple(px, px, 2)
            return self.ikon.get(kunci)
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
        pos = self.tata_letak()
        if not pos:
            return None
        i = min(range(len(pos)), key=lambda k: abs(pos[k][1] - ey))
        return self.apps[i]

    def jendela_tampil(self, info):
        jenis = (Wnck.WindowType.NORMAL, Wnck.WindowType.DIALOG)
        return [w for w in self.jendela_milik(info) if w.get_window_type() in jenis and not w.is_skip_tasklist()]

    def tutup_popup(self):
        if self.popup:
            self.popup.destroy()
        self.popup, self.popup_ikon, self.popup_isi = None, None, ()
        self.menunggu = self.ditinggal = None

    def buka_popup(self, i, jendela):
        self.tutup_popup()
        info = self.apps[i]
        x, y = self.posisi()[i]
        self.popup = Popup(jendela, self.muat(info, 48), self.tutup_popup)
        self.popup_ikon, self.popup_isi = i, tuple(w.get_xid() for w in jendela)
        self.popup.show_all()
        _min, ukuran = self.popup.get_preferred_size()
        px = int(self.geo.x + x + (MAJU + 26) * self.s)
        py = int(self.geo.y + y - ukuran.height / 2)
        py = max(self.geo.y + 8, min(py, self.geo.y + self.geo.height - ukuran.height - 8))
        self.popup.move(px, py)
        self.set_tooltip_text(None)

    def pantau_popup(self):
        if self.menu_klik:
            return True
        sekarang = GLib.get_monotonic_time() / 1e6
        i = None
        if self.mouse and self.get_visible() and self.target == 1.0:
            info = self.terdekat(self.mouse[1])
            i = self.apps.index(info) if info else None
        _s, mx, my = Gdk.Display.get_default().get_default_seat().get_pointer().get_position()
        if i is not None and S["popup_aktif"]:
            jendela = self.jendela_tampil(self.apps[i])
            if jendela:
                self.ditinggal = None
                isi = tuple(w.get_xid() for w in jendela)
                if self.popup_ikon == i and self.popup_isi == isi:
                    self.menunggu = None
                elif not self.menunggu or self.menunggu[0] != i:
                    self.menunggu = (i, sekarang)
                elif sekarang - self.menunggu[1] >= (0.1 if self.popup else JEDA_POPUP):
                    self.buka_popup(i, jendela)
                return True
        self.menunggu = None
        if self.popup:
            if self.popup.berisi(mx, my):
                self.ditinggal = None
            elif self.ditinggal is None:
                self.ditinggal = sekarang
            elif sekarang - self.ditinggal >= JEDA_TUTUP:
                self.tutup_popup()
        return True

    def gerak(self, _w, ev):
        self.mouse = (ev.x, ev.y)
        info = self.terdekat(ev.y)
        # aplikasi yang sedang berjalan memakai pop-up, bukan tooltip
        self.set_tooltip_text(info.get_name() if info and not (S["popup_aktif"] and self.jendela_tampil(info)) else None)
        self.queue_draw()

    def keluar(self, *_):
        self.mouse = None
        self.queue_draw()

    def klik(self, _w, ev):
        # klik ganda mengirim event tambahan (2BUTTON_PRESS); cukup proses tekanan biasa
        if ev.type != Gdk.EventType.BUTTON_PRESS or ev.button not in (1, 2, 3):
            return
        self.mouse = (ev.x, ev.y)
        self.tutup_popup()
        info = self.terdekat(ev.y)
        if not info:
            return
        if ev.button == 3:
            self.buka_menu_klik(info, ev)
            return True       # sudah ditangani; jangan diteruskan lagi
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
            sekarang = GLib.get_monotonic_time() / 1e6
            kunci = info.get_filename()
            if sekarang - self.dibuka.get(kunci, -JEDA_BUKA) >= JEDA_BUKA:
                self.dibuka[kunci] = sekarang
                self.jendela_baru(info)

    def peluncur(self, info):
        """File .desktop untuk membuka jendela baru; None bila tidak diketahui."""
        if not isinstance(info, Berjalan):
            return info
        for a in Gio.AppInfo.get_all():
            if not isinstance(a, Gio.DesktopAppInfo):
                continue
            nama = {(a.get_id() or "")[:-8].lower(), (a.get_startup_wm_class() or "").lower()}
            if info.kunci in nama:
                return a
        return None

    def jendela_baru(self, info):
        app = self.peluncur(info)
        if not app:
            return
        aksi = next((a for a in app.list_actions() if a.lower() in ("new-window", "newwindow")), None)
        if aksi:
            app.launch_action(aksi, None)
        else:
            app.launch([], None)

    def buka_menu_klik(self, info, ev):
        """Klik kanan: pengganti menu jendela di panel bawah."""
        milik = {w.get_xid() for w in self.jendela_tampil(info)}
        # yang paling atas di tumpukan = jendela yang terakhir dipakai
        urut = [w for w in self.wnck.get_windows_stacked() if w.get_xid() in milik]
        xids = [w.get_xid() for w in urut]
        utama = urut[-1] if urut else None
        besar = bool(utama and utama.is_maximized())
        target = xids[-1:]

        def maksimal(_m):
            for w in cari_jendela(target):
                waktu = Gtk.get_current_event_time()
                if besar:
                    w.unmaximize()
                else:
                    w.maximize()
                w.activate(waktu)

        def tutup(daftar):
            for x in daftar:       # ditutup baik-baik, aplikasi masih bisa menanyakan simpan
                aksi_jendela(x, "close")

        def kecilkan(_m):
            for w in cari_jendela(target):
                w.minimize()

        menu = Gtk.Menu()
        for teks, aktif, aksi in (
                ("New Window", self.peluncur(info) is not None, lambda _m: self.jendela_baru(info)),
                (None, True, None),
                ("Minimize", bool(utama and not utama.is_minimized()), kecilkan),
                ("Unmaximize" if besar else "Maximize", utama is not None, maksimal),
                (None, True, None),
                ("Close Others", len(xids) > 1, lambda _m: tutup(xids[:-1])),
                ("Close All", bool(xids), lambda _m: tutup(xids))):
            if teks is None:
                menu.append(Gtk.SeparatorMenuItem())
                continue
            butir = Gtk.MenuItem(label=teks)
            butir.set_sensitive(aktif)
            butir.connect("activate", aksi)
            menu.append(butir)
        menu.show_all()
        self.set_tooltip_text(None)
        menu.attach_to_widget(self, None)
        menu.connect("deactivate", self.menu_selesai)
        self.menu_klik = menu
        menu.popup_at_pointer(ev)

    def menu_selesai(self, menu):
        if self.menu_klik is menu:
            self.menu_klik = None
        # dibuang belakangan: aksi butir baru dijalankan sesudah menu ditutup
        GLib.idle_add(lambda: menu.destroy() and False)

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
        self.segarkan_aplikasi()
        # sembunyi bila ikon tersentuh jendela; bisa diintip dengan mendorong mouse ke tepi kiri
        seat = Gdk.Display.get_default().get_default_seat()
        _s, mx, my = seat.get_pointer().get_position()
        di_tepi = mx <= self.geo.x + 1 and self.geo.y <= my < self.geo.y + self.h
        if di_tepi:
            self.intip = True
        elif mx >= self.geo.x + 90 * self.s:
            self.intip = False
        # selama pop-up terbuka, dock tidak boleh bersembunyi
        tampil = self.intip or self.popup is not None or self.menu_klik is not None or not (S["sembunyi_otomatis"] and self.tertutup())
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

if __name__ == "__main__":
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
