# Deploy Ignis.Api ke Fly.io

Yang di-deploy hanya **backend** (`Ignis.Api`). Database tetap di Supabase, dan aplikasi desktop tetap dipasang di komputer pengguna.

```mermaid
flowchart LR
    APP["Aplikasi desktop<br/>(komputer pengguna)"] -- "HTTPS" --> FLY["Fly.io<br/>Ignis.Api (Singapura)"]
    FLY --> SB[("Supabase<br/>PostgreSQL (Mumbai)")]
    FLY --> EXT["NASA FIRMS dan OpenWeather"]
```

File yang sudah disiapkan di repo: [Dockerfile](../Dockerfile), [.dockerignore](../.dockerignore), [fly.toml](../fly.toml), [deploy/fly-secrets.ps1](../deploy/fly-secrets.ps1), [.github/workflows/fly-deploy.yml](../.github/workflows/fly-deploy.yml).

## Cara A: lewat repo GitHub (deploy otomatis)

Setelah disiapkan sekali, setiap `git push` yang mengubah backend (`Ignis.Api`, `Ignis.Shared`, `Dockerfile`, `fly.toml`) di branch `main`
akan men-deploy ulang lewat GitHub Actions ([fly-deploy.yml](../.github/workflows/fly-deploy.yml)). Tidak perlu Docker di komputer Anda.

**Sekali saja (butuh terminal, tapi hanya untuk membuat aplikasi dan token):**

1. Daftar di https://fly.io (Fly meminta kartu pembayaran), pasang flyctl: `iwr https://fly.io/install.ps1 -useb | iex`, buka terminal baru, lalu `fly auth login`.
2. Dari root repo, buat aplikasi **tanpa deploy** dan volumenya:
   ```powershell
   fly launch --no-deploy --copy-config --name ignis-api-anda --region sin
   fly volumes create ignis_data --region sin --size 1
   ```
   (Jawab "No" bila ditanya database/Redis.) Bila nama aplikasi berubah, `fly.toml` ikut diperbarui: commit dan push perubahan itu.
3. Kirim rahasia dari `.env` (nilainya tidak ditampilkan): `powershell -File deploy\fly-secrets.ps1`.
   Alternatif tanpa terminal: dashboard Fly → aplikasi → **Secrets** → isi `Supabase__DbUrl`, `Jwt__Key`, `Admin__Email`, `Admin__Password`, `Admin__Name`, dan sisanya.
4. Buat token deploy: `fly tokens create deploy -a ignis-api-anda`. Salin hasilnya.
5. Di GitHub: repo → **Settings → Secrets and variables → Actions → New repository secret**, nama `FLY_API_TOKEN`, isi token tadi.
6. Jalankan pertama kali: repo → tab **Actions** → **Deploy backend ke Fly.io** → **Run workflow**. Selanjutnya otomatis setiap push ke `main` yang menyentuh backend.

Pantau di tab Actions. Bila hijau, cek `https://ignis-api-anda.fly.dev/health`.

## Cara B: langsung dari terminal

Setelah langkah 1 sampai 3 di atas, cukup `fly deploy` dari root repo.

## Yang sudah diatur

| Hal | Cara |
|---|---|
| HTTPS | `force_https = true`; sertifikat otomatis dari Fly |
| IP klien yang benar | `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true` agar pembatas laju per IP tidak menganggap semua pengguna satu IP |
| Server tidak tidur | `auto_stop_machines = "off"` dan `min_machines_running = 1`, supaya sinkronisasi FIRMS otomatis (`Sync__Enabled=true`) berjalan |
| Satu instance | Kunci login dan pembatas laju disimpan di memori; **jangan** menambah mesin (`fly scale count` harus tetap 1) |
| Kunci enkripsi | Volume `/data` (`DataProtection__KeysPath`) agar override API key dari aplikasi tetap terbaca setelah deploy ulang |
| Cek kesehatan | `GET /health` tiap 30 detik |
| Tanpa data demo | `Storage__SeedDemoData=false` |

Rahasia yang dikirim: `Supabase__DbUrl`, `Jwt__Key`, `Admin__*`, `Google__*`, `Integrations__FirmsKey`, `Integrations__WeatherKey`.
Mengubahnya nanti: `fly secrets set NAMA=nilai` (mesin restart otomatis).

## Menghubungkan aplikasi desktop

Ganti alamat API bawaan di `Ignis.Frontend/Services/Admin/AppSettings.cs` dari `http://localhost:5000/` menjadi `https://ignis-api-anda.fly.dev/`,
lalu publish ulang aplikasi. Untuk uji tanpa mengubah kode, set variabel lingkungan `IGNIS_API_URL` sebelum membuka aplikasi.

## Masalah umum

| Gejala | Penyebab / perbaikan |
|---|---|
| Deploy gagal di tahap build | Lihat log build; pastikan dijalankan dari root repo |
| `/health` tidak menjawab | `fly logs`; biasanya `Supabase__DbUrl` salah atau Supabase menolak koneksi |
| 429 untuk semua pengguna | Header forwarded tidak aktif; pastikan `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true` ada di Dockerfile |
| Override API key hilang setelah deploy | Volume `ignis_data` belum dibuat atau tidak ter-mount |
| Login Google gagal | Tidak terkait Fly; lihat [google-oauth.md](google-oauth.md) |

## Biaya dan keamanan

- Mesin `shared-cpu-1x` 512 MB yang selalu hidup berbiaya beberapa dolar per bulan, ditambah volume 1 GB. Cek dashboard Fly untuk angka terkini.
- Jangan masukkan `.env` ke image (sudah dikecualikan di `.dockerignore`). Rahasia hanya lewat `fly secrets`.
- Ganti password Supabase dan `Jwt__Key` yang sudah pernah dibagikan sebelum membuka ke publik.
