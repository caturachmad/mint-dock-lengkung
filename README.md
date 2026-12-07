# mint-dock-lengkung

Tampilan desktop Linux Mint Cinnamon: dock melengkung, kolom tanggal, info sistem, dan tombol jendela berwarna.

## Fitur

- **Dock melengkung** di kiri: zoom saat disorot, animasi geser, sembunyi hanya saat jendela menyentuh ikon.
- **Menu klik kanan** di dock kiri: New Window, Minimize, Maximize, Close Others, Close All.
- **Pop-up jendela**: arahkan kursor ke ikon aplikasi yang berjalan untuk melihat cuplikan, pindah, atau menutup jendelanya.
- **Ikon sistem** di kanan: Wi-Fi, Bluetooth, suara, baterai, pengaturan, daya.
- **Tombol menu** yang menempel di desktop dan bisa digeser.
- **Atur Tampilan**: satu jendela untuk daftar aplikasi, animasi dock, ikon dock kanan, tombol menu, transparansi, tombol jendela, cuaca, dan panel bawah.
- **Transparansi** pada menu desktop dan System Settings (tanpa blur).
- **Kolom tanggal** melengkung dan **info sistem** (Conky), termasuk cuaca.
- **Tombol jendela** bulat: kuning (minimize), hijau (maximize), merah (tutup), tetap di kanan.

## Kebutuhan

- Linux Mint 22.x Cinnamon, sesi X11
- Koneksi internet dan akses `sudo` (hanya untuk memasang paket yang belum ada)
- Dirancang pada layar 1366x768. Ukuran lain diskalakan, tetapi belum diuji.

## Setup

```bash
git clone https://github.com/USERNAME/mint-dock-lengkung.git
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

- Ubah setelan: menu aplikasi, cari **Atur Tampilan**, lalu **Simpan & Terapkan**.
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
- Aplikasi di luar daftar muncul di ujung bawah dock kiri selama berjalan.

## Kredit

Tata letak terinspirasi dari tampilan desktop di channel YouTube Linux Fam. Skrip di repo ini ditulis sendiri dengan bantuan Claude, bukan salinan dari file mereka.
