# Catatan untuk penilai dan skenario penggunaan

Ringkasan singkat cara menjalankan Ignis dan hal yang perlu diketahui sebelum menilai.

## 1. Hal yang perlu diperhatikan

**Arsitektur dan deployment**
- Ignis terdiri dari dua program: **Backend** (`Ignis.Api`, ASP.NET Core) dan **Frontend** (`Ignis.Frontend`, aplikasi desktop WPF).
- **Backend belum di-deploy ke server.** Karena itu backend ikut dikirim dan dijalankan di komputer penilai (`http://localhost:5000`).
  Backend harus berjalan lebih dulu, baru Frontend dibuka. Cara termudah: `Jalankan-Ignis.bat` di folder paket.
- **Database sudah di-deploy** di **Supabase** (PostgreSQL di cloud). Backend terhubung lewat `Supabase__DbUrl` di `Backend\.env`.
  Tabel dibuat otomatis saat backend pertama kali start. Database kosong dari data demo (`Storage__SeedDemoData=false`).
- Backend dan Frontend dikirim **self-contained** (tidak perlu memasang .NET). Windows SmartScreen bisa memperingatkan
  karena `.exe` tidak bertanda tangan: pilih *More info → Run anyway*.

**Kebutuhan**
- **Koneksi internet wajib**: database Supabase, data titik api NASA FIRMS, cuaca OpenWeather, dan tile peta semuanya online.
  Jaringan yang memblokir koneksi PostgreSQL ke Supabase akan membuat backend gagal start.
- Port **5000** harus kosong.
- Rahasia (password database, kunci JWT, kunci API) ada di `Backend\.env`. Jangan dibagikan ke publik.
  Mereka akan diganti setelah penilaian.

**Perilaku data**
- Data hotspot diambil dari sumber nyata (FIRMS) dan disinkronkan oleh backend; jumlah dan lokasinya berubah sewaktu-waktu.
- Prediksi risiko dan simulasi penyebaran dihitung dari data cuaca nyata, jadi hasilnya bergantung pada kondisi saat ini.
- Semua pengguna baru dari **Daftar** berperan *Registered*. Hanya admin (akun dari `.env`) yang dapat mengubah role pengguna lain.

**Batasan yang diketahui**
- HTTPS belum dikonfigurasi (aman untuk `localhost`).
- Login Google bersifat opsional dan hanya berfungsi bila email penguji terdaftar sebagai *Test user* di Google Cloud.
  Login dengan email dan password sudah cukup untuk menilai semua fitur.
- Pembatas percobaan login tersimpan di memori: restart backend mengosongkannya.

## 2. Skenario penggunaan

Akun admin: lihat `BACA-DULU.txt` (email dan password dari `Backend\.env`).

### A. Sebagai admin
1. **Login admin**: jalankan aplikasi, masukkan email dan password admin. Anda masuk ke dasbor admin.
2. **Sinkronisasi data**: buka *Pengaturan*, periksa status integrasi FIRMS dan OpenWeather (*Connected*), lalu jalankan sinkronisasi.
   Titik api nyata muncul di peta dan di *Semua Hotspot*.
3. **Kelola hotspot manual**: buka *Hotspot Manual*, tambah hotspot (koordinat, tingkat kepercayaan, status), lalu ubah dan hapus.
   Buka *Detail* untuk melihat informasinya.
4. **Kelola pengguna**: buka *Pengguna*. Lihat daftar, nonaktifkan lalu aktifkan kembali sebuah akun
   (akun nonaktif tidak bisa login), dan **ubah role** pengguna menjadi Admin atau kembali ke Terdaftar.
   Aplikasi meminta konfirmasi; mengangkat menjadi admin menghapus lokasi tersimpan dan notifikasi pengguna itu.
5. **Keamanan**: admin tidak bisa mengubah role dirinya sendiri, dan admin aktif terakhir tidak bisa diturunkan.
6. **Riwayat**: buka *Riwayat* untuk melihat log aktivitas (login, perubahan hotspot, perubahan pengguna).
7. **Ganti password dan logout**: ganti password dari pengaturan akun, lalu logout. Token lama langsung tidak berlaku.

### B. Sebagai pengguna biasa
1. **Daftar**: pilih *Daftar*, isi nama, email, dan password (minimal 8 karakter, bukan password umum). Lalu login.
2. **Lihat peta**: peta menampilkan hotspot dan lencana ringkasan. Pilih sebuah hotspot untuk melihat detailnya.
3. **Prediksi risiko dan cuaca**: pilih lokasi pada peta untuk melihat kartu risiko kebakaran dan cuaca setempat.
4. **Simulasi penyebaran**: jalankan simulasi dari sebuah hotspot untuk melihat perkiraan arah dan penyebaran api.
5. **Lokasi tersimpan dan notifikasi**: simpan sebuah lokasi, lalu lihat notifikasi bila ada hotspot di sekitar lokasi itu.
6. **Pengaturan akun**: di *Keamanan Akun* ubah password. Setelah itu sesi tetap berlaku, sesi lama di tempat lain berakhir.
7. **Hak akses**: coba buka fitur admin (misalnya daftar pengguna) lewat API: pengguna biasa ditolak (HTTP 403).

### C. Skenario keamanan singkat (opsional)
1. Login dengan password salah 5 kali: akun terkunci sementara (pesan menunggu beberapa menit).
2. Login dengan akun yang dinonaktifkan admin: ditolak.
3. Logout lalu pakai token lama: ditolak (HTTP 401).

## Dokumen terkait
- [autentikasi.md](autentikasi.md): role, sesi, dan keamanan
- [supabase.md](supabase.md): database cloud
- [google-oauth.md](google-oauth.md): login Google
