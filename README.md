# mint-dock-lengkung

Tampilan desktop Linux Mint Cinnamon: dock melengkung, kolom tanggal, info sistem, dan tombol jendela berwarna.

## Fitur

- **Dock melengkung** di kiri: zoom saat disorot, animasi geser, sembunyi hanya saat jendela menyentuh ikon.
- **Atur Dock**: jendela untuk menambah, menghapus, dan mengurutkan aplikasi.
- **Kolom tanggal** melengkung dan **info sistem** (Conky), termasuk cuaca.
- **Tombol jendela** bulat: kuning (minimize), hijau (maximize), merah (tutup), tetap di kanan.

## Kebutuhan

- Linux Mint 22.x Cinnamon, sesi X11
- Koneksi internet dan akses `sudo` (hanya untuk memasang paket yang belum ada)
- Dirancang pada layar 1366x768. Ukuran lain diskalakan, tetapi belum diuji.

## Setup

```bash
git clone https://github.com/caturachmad/mint-dock-lengkung.git
cd mint-dock-lengkung
bash setup.sh
```

Jangan jalankan dengan `sudo`. Setelah selesai, logout lalu login lagi.

| Perintah | Hasil |
|---|---|
| `bash setup.sh` | Pasang semua, kota cuaca Purwakarta |
| `KOTA=Bandung bash setup.sh` | Kota cuaca lain |
| `bash setup.sh --tanpa-tombol` | Tombol jendela tidak diubah |

## Yang diubah di sistem

- Paket: `conky-all`, `curl`, `git`, `python3-gi`, `gir1.2-wnck-3.0` (bila belum ada)
- Tema ikon diganti ke Tela-circle-nord dan panel Cinnamon dibuat auto-hide
- Plank dimatikan dan autostart-nya (`~/.config/autostart/plank.desktop`) dihapus
- Blok CSS ditambahkan ke `~/.config/gtk-3.0/gtk.css` dan `gtk-4.0/gtk.css`
- Autostart untuk Conky dan dock

## Layanan dan unduhan pihak luar

- Cuaca diambil dari [wttr.in](https://wttr.in), nama kota dikirim ke sana.
- Font [Exo 2](https://github.com/google/fonts/tree/main/ofl/exo2) dari Google Fonts.
- Ikon [Tela-circle](https://github.com/vinceliuice/Tela-circle-icon-theme) oleh vinceliuice. `setup.sh` menjalankan `install.sh` miliknya pada commit yang dikunci.

## Pemakaian

- Atur aplikasi: menu aplikasi, cari **Atur Dock**, lalu **Simpan & Terapkan**.
- Dock tersembunyi: dorong mouse ke tepi kiri.
- Tombol jendela belum berubah: tekan Alt+F2, ketik `r`, Enter.

## Uninstall

```bash
bash uninstall.sh
```

Tema ikon dan setelan panel lama dikembalikan. Paket, font, dan ikon yang terpasang dibiarkan. Autostart Plank tidak dibuat ulang.

## Keterbatasan

- Tidak mendukung Wayland.
- Aplikasi dengan bilah judul sendiri (misalnya Electron) tetap memakai tombolnya.
- Aplikasi yang tidak ada di daftar dock tidak muncul saat berjalan.

## Kredit

Tata letak terinspirasi dari tampilan desktop di channel YouTube Linux Fam. Skrip di repo ini ditulis sendiri dengan bantuan Claude, bukan salinan dari file mereka.
