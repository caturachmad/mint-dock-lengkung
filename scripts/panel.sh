#!/usr/bin/env bash
# Panel "Atur Tampilan": semua setelan dock, menu, dan desktop tanpa edit file.
# Pakai:  bash scripts/panel.sh   (tanpa sudo)
set -euo pipefail
DIR="$HOME/.local/share/dock-lengkung"
MENU="$HOME/.local/share/applications"
[[ -f "$DIR/dock.py" ]] || { echo "Dock belum terpasang. Jalankan scripts/dock.sh dulu." >&2; exit 1; }
mkdir -p "$MENU"
# dipakai panel untuk memasang/melepas tombol jendela
install -m 755 -- "$(dirname -- "${BASH_SOURCE[0]}")/tombol.sh" "$DIR/tombol.sh"

cat > "$DIR/panel.py" <<'PY'
#!/usr/bin/python3 -I
import importlib.util, json, os, re, subprocess
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, Gio

DIR = os.path.expanduser("~/.local/share/dock-lengkung")
DAFTAR = os.path.join(DIR, "aplikasi.txt")
DOCK = os.path.join(DIR, "dock.py")
TAMBAHAN = os.path.join(DIR, "tambahan.py")
TOMBOL = os.path.join(DIR, "tombol.sh")
CONKY = os.path.expanduser("~/.config/conky/kolom-tanggal")
CONKY_AUTO = os.path.expanduser("~/.config/autostart/conky-kolom-tanggal.desktop")
GTK_CSS = os.path.expanduser("~/.config/gtk-3.0/gtk.css")
MAKS = 18
spec = importlib.util.spec_from_file_location("dock", DOCK)
dock = importlib.util.module_from_spec(spec); spec.loader.exec_module(dock)

IKON_KANAN = [("wifi", "Wi-Fi"), ("bluetooth", "Bluetooth"), ("suara", "Suara"), ("baterai", "Baterai"),
              ("pengaturan", "Pengaturan"), ("daya", "Daya (matikan / logout)")]

def baca(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return ""

def tulis(path, isi):
    with open(path + ".baru", "w") as f:
        f.write(isi)
    os.chmod(path + ".baru", os.stat(path).st_mode if os.path.exists(path) else 0o644)
    os.replace(path + ".baru", path)

def panel_autohide():
    """Nilai gsettings panels-autohide, atau None bila bukan di Cinnamon."""
    sumber = Gio.SettingsSchemaSource.get_default()
    if not sumber or not sumber.lookup("org.cinnamon", True):
        return None
    return list(Gio.Settings.new("org.cinnamon").get_strv("panels-autohide"))

def keadaan_sistem():
    """Setelan yang hidup di luar setelan.json; dibaca dari sumber aslinya."""
    kota = re.search(r'^KOTA="(.*)"$', baca(os.path.join(CONKY, "cuaca.sh")), re.M)
    autohide = panel_autohide()
    return {"tombol": ">>> tombol-macos >>>" in baca(GTK_CSS),
            "conky": "X-GNOME-Autostart-enabled=false" not in baca(CONKY_AUTO),
            "kota": kota.group(1) if kota else None,
            "autohide": None if not autohide else all(v.endswith(":true") for v in autohide)}

def baris_geser(kotak, teks, kunci, nilai, angka):
    bawah, atas = dock.RENTANG[kunci]
    digit = 0 if isinstance(dock.BAWAAN[kunci], int) else 2
    geser = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, bawah, atas, 1 if digit == 0 else 0.01)
    geser.set_digits(digit); geser.set_value(nilai); geser.set_hexpand(True)
    geser.set_value_pos(Gtk.PositionType.RIGHT)
    baris = Gtk.Box(spacing=10)
    baris.pack_start(Gtk.Label(label=teks, xalign=0, width_chars=24), False, False, 0)
    baris.pack_start(geser, True, True, 0)
    kotak.add(baris)
    angka[kunci] = geser

def centang(kotak, teks, aktif):
    c = Gtk.CheckButton(label=teks); c.set_active(aktif); kotak.add(c)
    return c

def catatan(kotak, teks):
    label = Gtk.Label(label=teks, xalign=0, wrap=True, max_width_chars=55)
    label.get_style_context().add_class("dim-label")
    kotak.add(label)

def halaman(buku, judul):
    kotak = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, border_width=12)
    buku.append_page(kotak, Gtk.Label(label=judul))
    return kotak

def info_dari(p):
    try:
        return (Gio.DesktopAppInfo.new_from_filename(p) if p.startswith("/")
                else Gio.DesktopAppInfo.new(p))
    except TypeError:
        return None

def baris_data(p):
    info = info_dari(p)
    if info:
        return [info.get_icon(), info.get_name(), p]
    return [Gio.ThemedIcon.new("dialog-warning"), os.path.basename(p) + " (tidak ditemukan)", p]

def tabel(model):
    view = Gtk.TreeView(model=model, headers_visible=False)
    kolom = Gtk.TreeViewColumn()
    gambar = Gtk.CellRendererPixbuf(stock_size=Gtk.IconSize.DND, xpad=6, ypad=3)
    teks = Gtk.CellRendererText()
    kolom.pack_start(gambar, False); kolom.add_attribute(gambar, "gicon", 0)
    kolom.pack_start(teks, True); kolom.add_attribute(teks, "text", 1)
    view.append_column(kolom)
    gulir = Gtk.ScrolledWindow(vexpand=True, hexpand=True, shadow_type=Gtk.ShadowType.IN)
    gulir.add(view)
    return view, gulir

class Panel(Gtk.Window):
    def __init__(self):
        super().__init__(title="Atur Tampilan")
        self.set_default_size(540, 540)
        self.set_border_width(10)
        self.model = Gtk.ListStore(Gio.Icon, str, str)
        if os.path.exists(DAFTAR):
            with open(DAFTAR) as f:
                for p in (b.strip() for b in f):
                    if p and not p.startswith("#"):
                        self.model.append(baris_data(p))
        luar = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.add(luar)
        buku = Gtk.Notebook()
        luar.pack_start(buku, True, True, 0)
        kotak = halaman(buku, "Aplikasi")
        kotak.add(Gtk.Label(label="Urutan di sini = urutan ikon dari atas ke bawah", xalign=0))
        self.view, gulir = tabel(self.model)
        kotak.pack_start(gulir, True, True, 0)
        tombol = Gtk.Box(spacing=6)
        for nama, aksi in (("Tambah…", self.tambah), ("Hapus", self.hapus),
                           ("Naik", lambda *_: self.geser(-1)), ("Turun", lambda *_: self.geser(1))):
            b = Gtk.Button(label=nama); b.connect("clicked", aksi); tombol.pack_start(b, True, True, 0)
        kotak.add(tombol)
        self.buat_halaman_setelan(buku)
        aksi = Gtk.Box(spacing=6)
        awal = Gtk.Button(label="Kembalikan bawaan")
        awal.connect("clicked", self.bawaan)
        aksi.pack_start(awal, False, False, 0)
        simpan = Gtk.Button(label="Simpan & Terapkan")
        simpan.get_style_context().add_class("suggested-action")
        simpan.connect("clicked", self.terapkan)
        aksi.pack_start(simpan, True, True, 0)
        luar.add(aksi)
        self.status = Gtk.Label(xalign=0, wrap=True, max_width_chars=60)
        luar.add(self.status)

    def buat_halaman_setelan(self, buku):
        s = dock.muat_setelan()
        self.sistem = keadaan_sistem()
        self.angka, self.pilihan = {}, {}

        k = halaman(buku, "Dock kiri")
        self.pilihan["sembunyi_otomatis"] = centang(k, "Sembunyi saat jendela menyentuh ikon (kedua dock)", s["sembunyi_otomatis"])
        self.pilihan["aplikasi_lain"] = centang(k, "Tampilkan aplikasi berjalan yang tidak di-pin", s["aplikasi_lain"])
        self.pilihan["popup_aktif"] = centang(k, "Pop-up jendela saat ikon disorot", s["popup_aktif"])
        baris_geser(k, "Jeda pop-up (detik)", "jeda_popup", s["jeda_popup"], self.angka)
        baris_geser(k, "Lama animasi (detik)", "durasi_dock", s["durasi_dock"], self.angka)
        baris_geser(k, "Perbesaran ikon disorot", "perbesar", s["perbesar"], self.angka)
        baris_geser(k, "Ikon maju ke kanan", "maju", s["maju"], self.angka)
        baris_geser(k, "Jarak ke ikon tetangga", "renggang", s["renggang"], self.angka)

        k = halaman(buku, "Dock kanan")
        self.pilihan["kanan_aktif"] = centang(k, "Tampilkan dock kanan", s["kanan_aktif"])
        catatan(k, "Ikon yang ditampilkan:")
        self.ikon_kanan = {nama: centang(k, teks, nama in s["kanan_ikon"]) for nama, teks in IKON_KANAN}

        k = halaman(buku, "Menu & transparansi")
        self.pilihan["menu_aktif"] = centang(k, "Tampilkan tombol menu di desktop", s["menu_aktif"])
        ulang = Gtk.Button(label="Kembalikan tombol menu ke kiri bawah", halign=Gtk.Align.START)
        ulang.connect("clicked", self.reset_posisi)
        k.add(ulang)
        baris_geser(k, "Kepekatan latar menu", "kabut_menu", s["kabut_menu"], self.angka)
        baris_geser(k, "Kepekatan System Settings", "buram_pengaturan", s["buram_pengaturan"], self.angka)
        catatan(k, "Makin kecil angkanya makin tembus pandang. 1.00 = pekat.")

        k = halaman(buku, "Desktop")
        self.c_tombol = centang(k, "Tombol jendela berwarna ala macOS", self.sistem["tombol"])
        catatan(k, "Setelah diubah: tekan Alt+F2, ketik r, Enter, lalu buka ulang aplikasinya.")
        self.c_conky = centang(k, "Tampilkan kolom tanggal dan info sistem", self.sistem["conky"])
        self.kota = Gtk.Entry(text=self.sistem["kota"] or "", hexpand=True)
        baris = Gtk.Box(spacing=10)
        baris.pack_start(Gtk.Label(label="Kota cuaca", xalign=0, width_chars=24), False, False, 0)
        baris.pack_start(self.kota, True, True, 0)
        k.add(baris)
        if self.sistem["kota"] is None:
            self.c_conky.set_sensitive(False); self.kota.set_sensitive(False)
            catatan(k, "Kolom tanggal belum terpasang (jalankan scripts/desktop.sh).")
        self.c_autohide = centang(k, "Panel bawah Cinnamon sembunyi otomatis", bool(self.sistem["autohide"]))
        if self.sistem["autohide"] is None:
            self.c_autohide.set_sensitive(False)

    def reset_posisi(self, *_):
        try:
            os.remove(os.path.join(DIR, "menu-posisi.txt"))
        except FileNotFoundError:
            pass
        self.status.set_text("Posisi direset. Klik Simpan & Terapkan.")

    def bawaan(self, *_):
        for kunci, geser in self.angka.items():
            geser.set_value(dock.BAWAAN[kunci])
        for kunci, c in self.pilihan.items():
            c.set_active(dock.BAWAAN[kunci])
        for nama, c in self.ikon_kanan.items():
            c.set_active(nama in dock.BAWAAN["kanan_ikon"])
        self.status.set_text("Setelan dock dan menu kembali ke bawaan (daftar aplikasi tidak diubah). "
                             "Klik Simpan & Terapkan.")

    def kumpulkan(self):
        s = {k: c.get_active() for k, c in self.pilihan.items()}
        for kunci, geser in self.angka.items():
            nilai = geser.get_value()
            s[kunci] = int(round(nilai)) if isinstance(dock.BAWAAN[kunci], int) else round(nilai, 2)
        s["kanan_ikon"] = [n for n, c in self.ikon_kanan.items() if c.get_active()]
        return s

    def terapkan_sistem(self):
        """Hanya yang berubah sejak panel dibuka. Mengembalikan daftar pesan masalah."""
        lama, masalah = self.sistem, []
        if self.c_tombol.get_active() != lama["tombol"]:
            perintah = ["bash", TOMBOL] + ([] if self.c_tombol.get_active() else ["--hapus"])
            if subprocess.run(perintah, stdout=subprocess.DEVNULL).returncode:
                masalah.append("Tombol jendela gagal diubah.")
        if lama["kota"] is not None:
            kota, tampil = self.kota.get_text().strip(), self.c_conky.get_active()
            ganti_kota = kota != lama["kota"]
            if ganti_kota and not re.fullmatch(r"[A-Za-z .-]+", kota):
                masalah.append("Nama kota hanya boleh huruf, spasi, titik, strip.")
                ganti_kota = False
            if ganti_kota:
                berkas = os.path.join(CONKY, "cuaca.sh")
                tulis(berkas, re.sub(r'^KOTA=".*"$', 'KOTA="%s"' % kota, baca(berkas), count=1, flags=re.M))
            if tampil != lama["conky"] and os.path.exists(CONKY_AUTO):
                tulis(CONKY_AUTO, re.sub(r"^X-GNOME-Autostart-enabled=.*$",
                                         "X-GNOME-Autostart-enabled=%s" % str(tampil).lower(),
                                         baca(CONKY_AUTO), flags=re.M))
            if ganti_kota or tampil != lama["conky"]:
                subprocess.run(["pkill", "-f", "conky -c %s/" % CONKY], check=False)
                if tampil:     # conky berjalan sebagai daemon, jadi keluarannya tidak boleh ditunggu
                    subprocess.Popen([os.path.join(CONKY, "mulai.sh")], start_new_session=True,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        sembunyi = self.c_autohide.get_active()
        if lama["autohide"] is not None and sembunyi != lama["autohide"]:
            baru = ["%s:%s" % (v.rsplit(":", 1)[0], str(sembunyi).lower()) for v in panel_autohide()]
            Gio.Settings.new("org.cinnamon").set_strv("panels-autohide", baru)
            Gio.Settings.sync()
        self.sistem = keadaan_sistem()
        return masalah

    def terpilih(self):
        return self.view.get_selection().get_selected()[1]

    def tambah_path(self, p):
        if any(r[2] == p or (info_dari(r[2]) and info_dari(r[2]).get_filename() == p) for r in self.model):
            self.status.set_text("Aplikasi itu sudah ada di dock.")
        elif len(self.model) >= MAKS:
            self.status.set_text("Dock penuh (maksimal %d)." % MAKS)
        else:
            self.model.append(baris_data(p))
            self.status.set_text("Ditambahkan. Klik Simpan & Terapkan.")

    def tambah(self, *_):
        d = Gtk.Dialog(title="Pilih aplikasi", transient_for=self, modal=True)
        d.add_buttons("Batal", Gtk.ResponseType.CANCEL, "Tambah", Gtk.ResponseType.OK)
        d.set_default_size(420, 460)
        semua = Gtk.ListStore(Gio.Icon, str, str)
        for a in sorted(Gio.AppInfo.get_all(), key=lambda a: a.get_name().lower()):
            # Terminal bawaan ditandai "hanya GNOME/Unity", jadi disertakan manual
            tampil = a.should_show() or a.get_id() == "org.gnome.Terminal.desktop"
            if tampil and isinstance(a, Gio.DesktopAppInfo) and a.get_filename():
                semua.append([a.get_icon(), a.get_name(), a.get_filename()])
        cari = Gtk.SearchEntry(placeholder_text="Cari aplikasi…")
        saring = semua.filter_new()
        saring.set_visible_func(lambda m, it, _d: cari.get_text().lower() in (m[it][1] or "").lower())
        cari.connect("search-changed", lambda *_: saring.refilter())
        view, gulir = tabel(saring)
        view.connect("row-activated", lambda *_: d.response(Gtk.ResponseType.OK))
        isi = d.get_content_area(); isi.set_spacing(6); isi.set_border_width(8)
        isi.add(cari); isi.pack_start(gulir, True, True, 0)
        d.show_all()
        if d.run() == Gtk.ResponseType.OK:
            m, it = view.get_selection().get_selected()
            if it:
                self.tambah_path(m[it][2])
        d.destroy()

    def hapus(self, *_):
        it = self.terpilih()
        if it:
            self.model.remove(it)
            self.status.set_text("Dihapus. Klik Simpan & Terapkan.")
        else:
            self.status.set_text("Pilih dulu aplikasinya.")

    def geser(self, arah):
        it = self.terpilih()
        if not it:
            return
        i = self.model.get_path(it).get_indices()[0]
        j = i + arah
        if 0 <= j < len(self.model):
            self.model.swap(it, self.model.get_iter(j))
            self.status.set_text("Urutan diubah. Klik Simpan & Terapkan.")

    def simpan(self):
        sementara = DAFTAR + ".baru"
        with open(sementara, "w") as f:
            f.write("# Diatur lewat panel Atur Tampilan\n")
            f.writelines(r[2] + "\n" for r in self.model)
        os.replace(sementara, DAFTAR)

    def terapkan(self, *_):
        try:
            self.simpan()
            tulis(dock.BERKAS_SETELAN, json.dumps(self.kumpulkan(), indent=2) + "\n")
            masalah = self.terapkan_sistem()
        except OSError as e:
            self.status.set_text("Gagal menyimpan: %s" % e)
            return
        for program in (DOCK, TAMBAHAN):
            if os.path.exists(program):
                subprocess.run(["pkill", "-f", program], check=False)
                subprocess.Popen(["/usr/bin/python3", "-I", program], start_new_session=True,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.status.set_text(" ".join(masalah) if masalah else "Tersimpan dan diterapkan.")

if __name__ == "__main__":
    w = Panel()
    w.connect("destroy", Gtk.main_quit)
    w.show_all()
    Gtk.main()
PY

cat > "$MENU/atur-dock.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Atur Tampilan
Comment=Setelan dock, menu, dan desktop
Exec=/usr/bin/python3 -I "$DIR/panel.py"
Icon=preferences-system
Categories=Settings;
EOF
echo 'Selesai. Buka menu aplikasi, cari "Atur Tampilan".'
