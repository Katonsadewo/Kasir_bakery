# Kasir Donat

Aplikasi kasir toko donat: Flutter, offline-first (Drift/SQLite), sinkron ke Supabase (langkah 5).

## Menjalankan (komputer dengan Flutter terpasang)

```bash
# 1) buat folder platform Android (sekali saja), di dalam folder proyek ini
flutter create . --platforms=android --project-name kasir_donat --org id.kasirdonat

# 2) pasang dependensi dan hasilkan kode Drift
flutter pub get
dart run build_runner build

# 3) tes dan jalankan
flutter test
flutter run
```

`flutter create .` tidak menimpa `lib/`, `pubspec.yaml`, atau `test/` yang sudah ada.
Kalau perintah itu menulis ulang `test/widget_test.dart`, hapus file itu (tidak dipakai).

## Struktur

- `lib/core` – format Rupiah, waktu WIB, UUID
- `lib/data` – skema Drift (`tables.dart`), database, data awal (`seed.dart`), provider
- `lib/data/repositories` – aturan login PIN dan shift
- `lib/features` – layar: login, beranda, shift, pengguna, pratinjau menu
