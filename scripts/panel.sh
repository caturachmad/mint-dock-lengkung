#!/usr/bin/env bash
# Panel "Atur Dock": tambah, hapus, dan urutkan ikon dock tanpa edit file.
# Pakai:  bash scripts/panel.sh   (tanpa sudo)
set -euo pipefail
DIR="$HOME/.local/share/dock-lengkung"
MENU="$HOME/.local/share/applications"
[[ -f "$DIR/dock.py" ]] || { echo "Dock belum terpasang. Jalankan scripts/dock.sh dulu." >&2; exit 1; }
mkdir -p "$MENU"

cat > "$DIR/panel.py" <<'PY'
#!/usr/bin/python3 -I
import os, subprocess
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, Gio

DIR = os.path.expanduser("~/.local/share/dock-lengkung")
DAFTAR = os.path.join(DIR, "aplikasi.txt")
DOCK = os.path.join(DIR, "dock.py")
MAKS = 18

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
        super().__init__(title="Atur Dock")
        self.set_default_size(460, 520)
        self.set_border_width(10)
        self.model = Gtk.ListStore(Gio.Icon, str, str)
        if os.path.exists(DAFTAR):
            with open(DAFTAR) as f:
                for p in (b.strip() for b in f):
                    if p and not p.startswith("#"):
                        self.model.append(baris_data(p))
        kotak = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.add(kotak)
        kotak.add(Gtk.Label(label="Urutan di sini = urutan ikon dari atas ke bawah", xalign=0))
        self.view, gulir = tabel(self.model)
        kotak.pack_start(gulir, True, True, 0)
        tombol = Gtk.Box(spacing=6)
        for nama, aksi in (("Tambah…", self.tambah), ("Hapus", self.hapus),
                           ("Naik", lambda *_: self.geser(-1)), ("Turun", lambda *_: self.geser(1))):
            b = Gtk.Button(label=nama); b.connect("clicked", aksi); tombol.pack_start(b, True, True, 0)
        kotak.add(tombol)
        simpan = Gtk.Button(label="Simpan & Terapkan")
        simpan.get_style_context().add_class("suggested-action")
        simpan.connect("clicked", self.terapkan)
        kotak.add(simpan)
        self.status = Gtk.Label(xalign=0)
        kotak.add(self.status)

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
            if a.should_show() and isinstance(a, Gio.DesktopAppInfo) and a.get_filename():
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
            f.write("# Diatur lewat panel Atur Dock\n")
            f.writelines(r[2] + "\n" for r in self.model)
        os.replace(sementara, DAFTAR)

    def terapkan(self, *_):
        self.simpan()
        subprocess.run(["pkill", "-f", DOCK], check=False)
        subprocess.Popen(["/usr/bin/python3", "-I", DOCK], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.status.set_text("Tersimpan, dock dimuat ulang.")

if __name__ == "__main__":
    w = Panel()
    w.connect("destroy", Gtk.main_quit)
    w.show_all()
    Gtk.main()
PY

cat > "$MENU/atur-dock.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Atur Dock
Comment=Tambah dan hapus aplikasi di dock
Exec=/usr/bin/python3 -I "$DIR/panel.py"
Icon=preferences-system
Categories=Settings;
EOF
echo 'Selesai. Buka menu aplikasi, cari "Atur Dock".'
