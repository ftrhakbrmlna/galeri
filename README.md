# Kala 3.2
Baru di 3.2: pop-up update di aplikasi dan video layar penuh.

## Cara mengirim update
1. Repo GitHub harus **publik** (aplikasi membaca GitHub Releases tanpa login).
2. Naikkan `version` di `pubspec.yaml` (misalnya 3.2.0 jadi 3.3.0) dan tulis isi perubahan di `UPDATE.md`.
3. Push ke branch utama. CI membuat rilis, lalu pop-up muncul saat aplikasi dibuka.

Versi 3.2 sendiri harus dipasang manual sekali, karena versi lama belum bisa memeriksa update.

Baru di 3.1: coretan di editor (9 brush + penghapus) dan 30 filter bergaya Instagram.
Baru di 3.0: widget bisa berisi kenangan, foto, atau video pilihan; geser ke atas untuk info; tampilan mengecil otomatis di layar sempit.
Build: unggah isi folder ini (termasuk `.github`) ke repo GitHub, buka Actions > Build APK, unduh artifact `apk`.
HP kentang umumnya pakai `arm64-v8a` atau `armeabi-v7a`.
APK ditandatangani dengan kunci debug dari CI; versi baru mungkin perlu uninstall dulu (favorit ikut hilang).

Ada: Library per tanggal, cubit kolom, filter, Select + share, menu tekan lama (Share, Favorite), layar penuh + zoom, Favorit, Video, folder HP.
Tahap 2: Sampah (30 hari), album, Disembunyikan (hanya di aplikasi ini), putar video. Uji hapus dulu dengan foto contoh yang punya cadangan.

Tahap 3: Copy, wallpaper, info, cari, dibuka dari aplikasi lain (VIEW, PICK, GET_CONTENT satu item).
Tahap 4: Edit (disimpan sebagai salinan JPEG, sisi terpanjang maks. 3000 px), Show in All Photos.
Belum: pilih banyak item dari aplikasi lain.
