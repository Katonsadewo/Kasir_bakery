# Panduan tampilan pink muda

Acuan visual untuk aplikasi kasir. Gambar `.png` di folder ini menunjukkan hasil akhirnya. Folder `html/` berisi sumbernya: baca nilai ukuran, warna, dan jarak dari `style="…"` di sana. Angka, nama, dan tanggal di dalamnya hanya contoh.

**Desain ini hanya mengatur tampilan.** Kalau desain berbeda dengan aturan di `CLAUDE.md`, ikuti `CLAUDE.md`.

| Gambar | Layar | Sumber |
|---|---|---|
| `1-kasir-paket-bayar.png` | Kasir HP, pilih rasa paket, pembayaran | `Main`, `Paket`, `Bayar` |
| `2-tablet-beranda.png` | Kasir tablet, beranda | `Tablet`, `Beranda` |
| `3-stok-laporan.png` | Stok, laporan harian | `Stok`, `Laporan` |
| `4-menu-harga.png` | Menu dan harga, tambah rasa, harga paket | `KelolaMenu`, `TambahRasa`, `HargaPaket` |
| `5-edit-rasa-saltbread-cek-sisa.png` | Edit rasa, kasir tab Saltbread, cek sisa kemarin | `EditRasa`, `KasirSaltbread`, `CekSisa` |

## Warna

| Nama | Hex | Dipakai untuk |
|---|---|---|
| ink | `#3A1426` | Semua teks utama, tombol "Mulai jualan", label Habis |
| muted | `#7A5565` | Teks keterangan di latar terang |
| onPinkMuted | `#5E2A42` | Teks keterangan di atas pink |
| pink | `#FFB3CB` | Tombol utama, tab aktif, batang grafik |
| pinkStrong | `#FFCADB` | Kartu utama: shift, total penjualan, kotak paket |
| pinkSoft | `#FFE4ED` | Tombol kedua, kotak rasa terpilih, latar stok |
| berry | `#B01E5B` | Angka jumlah di kotak rasa, bagian tunai, fokus |
| ring | `#E06A95` | Cincin stok dan garis kotak terpilih (bukan untuk teks) |
| background | `#FFF9FB` | Latar layar |
| surface | `#FFFFFF` | Kartu dan panel |
| line | `#F3DCE4` | Garis kartu |
| lineStrong | `#E8A5BD` | Garis kotak isian |
| warnBg / warnInk | `#FFF0D6` / `#6E3C00` | Peringatan, "Kurang" |
| okBg / okInk | `#DDF3EC` / `#07503F` | Kembalian, "Pas" |

- **Teks di atas pink selalu ink, tidak pernah putih.** Putih di atas pink muda tidak terbaca.
- Status tidak boleh dibedakan dengan warna saja. Selalu ada tulisannya.
- Warna kesalahan tetap merah tua yang jelas berbeda dari pink, dengan tulisan.

## Huruf dan ukuran

- Plus Jakarta Sans 500, 600, 700, 800, angka tabular. Laporan PDF tetap memakai Roboto.
- Judul layar 20/800, total besar 40/800, isi 15 sampai 16, keterangan paling kecil 13.
- Tombol utama tinggi 60 dengan sudut 18. Kartu sudut 20 sampai 24. Kotak isian sudut 14 sampai 16.
- Semua yang bisa diketuk minimal 44, di layar kasir 48.
- Kartu memakai garis tipis, tanpa bayangan.

## Ciri khas

- **Cincin stok**: sisa dibagi (sisa kemarin + produksi - dibuang). Donat berlubang, Bomboloni berisi. Angka sisa selalu tertulis di sebelahnya.
- **Gambar rasa**: ikon sederhana, bukan foto. Bentuknya donat berlubang, bulat berisi, roti, atau potongan kue, dengan warna dari rasa tersebut.
- **Kotak paket**: rasa yang dipilih masuk ke gambar kotak. Ketuk isinya untuk mengeluarkan.

## Layar yang belum digambar

Login dan PIN, buka shift, tutup shift, struk, riwayat, void, pengaturan, pengguna, dan unduh laporan mengikuti gaya yang sama: latar `background`, kartu putih bergaris tipis, satu tombol utama pink di bawah. Struk yang dibatalkan tetap harus jelas bertanda DIBATALKAN. Tutup shift tidak boleh menampilkan angka aplikasi sebelum kasir selesai menghitung.
