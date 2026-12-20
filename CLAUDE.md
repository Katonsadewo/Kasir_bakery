# Kasir Donat — konteks proyek

Aplikasi kasir (POS) untuk satu toko donat/bomboloni di Jakarta. Android dulu (HP + Xiaomi Pad SE), Flutter, offline-first (Drift/SQLite), sinkron ke Supabase (Postgres) di langkah 5. Bahasa UI dan komentar pengguna: Indonesia.

## Aturan bisnis yang tidak boleh dilanggar
- Uang = INTEGER rupiah (tanpa desimal). Waktu = epoch ms UTC; `business_date` = YYYY-MM-DD WIB.
- Transaksi selesai tidak pernah diubah/dihapus. Void = completed -> voided dengan PIN owner + alasan; stok kembali.
- Nama dan harga disalin (snapshot) ke `sale_items`/`sale_item_flavors`.
- **Menu: Kategori > Sub kategori > Rasa (harga per pcs di `flavors.price`).** Hanya owner yang mengubah, diperiksa di repository dan dicatat di `audit_log` (nilai lama dan baru). Tidak ada hapus, hanya berhenti jual dan jual lagi. Tab kasir dibentuk dari data.
- **Semua nama menu bisa diganti, jadi tidak boleh ada logika yang bergantung pada nama** (kecuali `seed.dart` dan `migrations.dart`). `products.name` sub kategori = nama pendek ("Topping"); nama lengkap dan label rasa dihitung di `lib/domain/menu.dart`. Ganti nama kategori ikut mengganti nama stok induknya; menu lain dengan satu sub kategori bernama sama berganti berdua.
- Bentuk gambar rasa disimpan per kategori (`categories.shape`: donut, filled, bread, cake, other; `FlavorShape`), dipilih owner, tidak ditebak dari nama.
- Rasa bisa dipindah ke sub kategori lain dan sejak itu memakai stok di tempat barunya; sisa di stok lama rasa tetap ada sampai dibuang atau dihitung habis. Penjualan lama tetap di stok, nama, dan harga saat dijual; laporan mengelompokkan per id dan nama saat dijual.
- Harga paket (`products.price`, hanya paket) terpisah dari harga satuan: semua rasa aktif di sub kategorinya boleh dipilih tanpa tambahan biaya. Pembandingnya total rasa termurah sampai termahal yang masih dijual; boleh lebih mahal dari yang termurah, dengan peringatan.
- Barang di keranjang yang harga atau sub kategorinya berubah tidak bisa dibayar sebelum diperbarui; ganti nama saja tidak menghalangi. Aturannya satu di `cartProblems`, dipakai layar dan checkout.
- **Stok:** Donat dan Bomboloni masing-masing satu stok induk untuk semua rasanya (`categories.stock_item_id`). Di kategori lain tiap rasa punya stok sendiri (`flavors.stock_item_id`, id `menuId('stock', <id rasa>)`), dibuat otomatis saat rasa ditambah atau dipindah ke sana; namanya selalu sama dengan label rasanya. Stok yang dipakai = stok kategori, atau bila tidak ada stok milik rasa. Tidak ada menu tanpa stok. Tiap pcs rasa, satuan atau isi paket, mengurangi 1.
- **Stok terbawa ke hari berikutnya dan tidak boleh minus.** Tersedia = semua produksi - terjual (completed) - dibuang + penyesuaian hasil hitung, dari semua tanggal; dihitung, tidak pernah disimpan. Terjual memakai salinan `stock_item_id` dan `business_date` di `sale_item_flavors`. `stock_days` hanya ditambah. `stock_items.carry_from` = catatan sebelum tanggal itu tidak dihitung, karena dulu stok mulai dari 0 tiap hari; laporannya tetap memakai aturan lama.
- Tutup shift: kasir menghitung semua stok yang masih ada atau bergerak selama shift itu, tanpa melihat angka aplikasi. Hitungan dan selisihnya disimpan di satu baris bertanggal saat shift ditutup, sehingga stok = hitungan. Dibuang dicatat terpisah dari koreksi salah ketik dan masuk `audit_log`. Di laporan, sisa kemarin selalu sama dengan sisa akhir hari sebelumnya.
- Rasa bisa ditandai habis untuk hari ini walau stoknya masih ada (`flavor_marks`, hanya ditambah, entri terbaru berlaku); aktif lagi besoknya atau dibatalkan manual. Rasa habis ditolak saat checkout. Jumlah topping tidak dihitung.
- Hanya **satu perangkat kasir** pada satu waktu; perangkat lain hanya cek/input stok dan lihat laporan. Pergantian peran: tutup shift dan sinkron dulu.
- Paket (bundle) punya menu sendiri di tab Paket, dipilih manual; harga tetap, rasa dipilih per jenis sebanyak isi paket. Tidak ada paket isi 12. Mix Bomboloni = Rp 62.000.
- Pembayaran: tunai dan QRIS fisik (kasir menandai lunas manual). Tanpa pajak, tanpa pre-order, tanpa printer (struk di layar + WhatsApp).
- Jalur transaksi tidak boleh memanggil jaringan. Kunci `service_role` Supabase tidak pernah ada di aplikasi.

## Sumber kebenaran
PRD: "PRD Aplikasi Kasir Donat (MVP)" (Claude Docs, artifact 21e9ff7e-dafd-477f-abdb-0336b964b181). Skema ada di `lib/data/tables.dart`, data awal di `lib/data/seed.dart`.

## Urutan pengerjaan
1 kerangka+DB+seed (selesai) · 2 login PIN + shift (selesai) · 3 layar kasir, bayar, struk (selesai) · 4 stok, peran perangkat, laporan (selesai) · 4b kelola menu dan harga (selesai) · 5 sinkron Supabase.

## Cara kerja
- Setiap perubahan skema Drift: naikkan `schemaVersion` + tulis migrasi + tes.
- Jalankan `dart run build_runner build --delete-conflicting-outputs`, `flutter analyze`, `flutter test` sebelum commit.
- Satu tahap = satu commit/PR berbahasa Indonesia yang jelas.
- Pakai agent `frontend-engineer` untuk layar/UI dan `backend-engineer` untuk data, aturan bisnis, dan sinkron.
