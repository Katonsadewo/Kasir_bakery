/// Bentuk gambar rasa, dipilih owner per kategori. Nama enum tersimpan di
/// `categories.shape`, jadi tidak boleh diganti.
enum FlavorShape {
  donut('Donat'),
  filled('Bulat berisi'),
  bread('Roti'),
  cake('Kue'),
  other('Lainnya');

  const FlavorShape(this.label);

  /// Untuk pilihan di form kategori.
  final String label;

  /// Nilai yang tidak dikenal, misal dari versi aplikasi yang lebih baru,
  /// menjadi [other].
  static FlavorShape parse(String? value) => values.firstWhere(
        (s) => s.name == value,
        orElse: () => other,
      );
}
