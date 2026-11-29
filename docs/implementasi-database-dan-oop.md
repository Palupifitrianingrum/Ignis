# Implementasi Database dan OOP pada Ignis

Dokumen ini menjelaskan dua hal pada proyek Ignis (aplikasi pemantau titik api/hotspot kebakaran hutan):

1. [Implementasi database](#bagian-1-implementasi-database): pilihan teknologi, ERD, struktur tabel, relasi, aturan data, dan contoh penerapannya.
2. [Implementasi OOP](#bagian-2-implementasi-oop): empat pilar (enkapsulasi, pewarisan, polimorfisme, abstraksi), class diagram, dan contoh kodenya.

Semua diagram memakai Mermaid, jadi tampil langsung di GitHub, VS Code (dengan pratinjau Markdown), atau https://mermaid.live.
Seluruh potongan kode di bawah diambil dari repositori ini; nama file ditulis di dekat tiap contoh.

Dokumen yang lebih rinci per topik: [database.md](database.md), [class-diagram.md](class-diagram.md), [konsep-oop.md](konsep-oop.md), [oop-feature.md](oop-feature.md).

---

## Gambaran arsitektur

Sebelum membahas database dan OOP, perlu tahu di mana keduanya berada.

```mermaid
flowchart LR
    FE["Ignis.Frontend<br/>(WPF, MVVM)"] -- "HTTP + JWT<br/>(DTO dari Ignis.Shared)" --> API["Ignis.Api<br/>(ASP.NET Core)"]
    API --> DB[("PostgreSQL<br/>Supabase / lokal")]
    API -- "CSV" --> FIRMS["NASA FIRMS<br/>(titik api satelit)"]
    API -- "JSON" --> OWM["OpenWeather<br/>(cuaca)"]
    SH["Ignis.Shared<br/>(DTO dan enum)"] -.dipakai.-> FE
    SH -.dipakai.-> API
```

| Proyek | Isi | Hubungan dengan topik dokumen ini |
|---|---|---|
| `Ignis.Api` | Server: `Domain` (entity), `Services`, `Endpoints`, `Data` (EF Core), `Integrations` | Seluruh logika OOP dan akses database |
| `Ignis.Shared` | DTO (`record`), enum | Kontrak data antara server dan desktop |
| `Ignis.Frontend` | Aplikasi desktop WPF | Pemakai API lewat HTTP; tidak menyentuh database |
| `Ignis.Tests` | Tes xUnit | Memverifikasi aturan domain dan API |

Entity pada `Ignis.Api/Domain` adalah kelas OOP sekaligus model database: EF Core memetakan kelas-kelas itu menjadi tabel.

---

# Bagian 1. Implementasi Database

## 1.1 Teknologi dan alasan pemilihan

| Aspek | Pilihan | Alasan |
|---|---|---|
| DBMS | **PostgreSQL** | Relasional, mendukung `CHECK`, indeks parsial, dan `SEQUENCE`; semuanya dipakai di proyek ini |
| Hosting | **Supabase** (PostgreSQL di cloud), atau PostgreSQL lokal | Backend belum di-deploy, tetapi database sudah online dan bisa diakses penilai |
| Akses data | **Entity Framework Core** + Npgsql | Memetakan kelas C# ke tabel, sehingga skema dan model OOP selalu searah |
| Pengujian | EF Core **InMemory** | Tes otomatis berjalan tanpa database sungguhan |

Pemilihan database ditentukan di [DatabaseTarget.cs](../Ignis.Api/Support/DatabaseTarget.cs) dengan urutan prioritas:

1. `Storage__Provider=InMemory` (eksplisit, untuk tes atau demo cepat)
2. `Supabase__DbUrl` terisi → Supabase
3. `Storage__Provider=Postgres` + `ConnectionStrings__Ignis` → PostgreSQL lokal
4. Selain itu → InMemory

Sambungan ke Supabase memakai **Session pooler** (Direct connection hanya IPv6) dan SSL wajib. Panduannya di [supabase.md](supabase.md).

## 1.2 ERD

ERD di bawah adalah hasil implementasi sebenarnya (sesuai [AppDbContext.cs](../Ignis.Api/Data/AppDbContext.cs) dan [schema.sql](../database/schema.sql)).
Kolom bertanda *tambahan* tidak ada pada ERD rancangan awal tetapi dibutuhkan fitur yang sudah berjalan.

```mermaid
erDiagram
    users ||--o| admins : "adalah (Admin)"
    users ||--o| registered_users : "adalah (Registered)"
    registered_users ||--o{ monitoring_areas : "membuat"
    registered_users ||--o{ notifications : "menerima"
    monitoring_areas ||--o{ notifications : "area yang terancam"
    hotspots ||--o| satellite_hotspots : "adalah (Satelit)"
    hotspots ||--o| manual_hotspots : "adalah (Manual)"
    hotspots ||--o{ notifications : "menghasilkan"
    hotspots ||--o{ weather_data : "memiliki cuaca"
    hotspots ||--o{ predictions : "dasar prediksi"
    weather_data |o--o{ predictions : "dipakai oleh"

    users {
        varchar user_id PK
        varchar name
        varchar email UK
        text password_hash
        varchar role "Admin | Registered"
        timestamp created_at
        boolean is_active "tambahan"
        int token_version "tambahan: pencabutan token"
        varchar google_subject UK "tambahan: login Google"
    }
    admins {
        varchar user_id PK,FK
    }
    registered_users {
        varchar user_id PK,FK
    }
    monitoring_areas {
        varchar area_id PK
        varchar user_id FK
        varchar name
        double latitude "tambahan: titik pusat"
        double longitude "tambahan: titik pusat"
        double min_latitude
        double max_latitude
        double min_longitude
        double max_longitude
        double radius "km"
    }
    hotspots {
        varchar hotspot_id PK
        varchar source "Satellite | Manual"
        double latitude
        double longitude
        timestamp detected_at
        double confidence
        double brightness
        varchar status "Active | Monitoring | Resolved"
    }
    satellite_hotspots {
        varchar hotspot_id PK,FK
        varchar satellite_name
        varchar instrument
        timestamp scan_time
    }
    manual_hotspots {
        varchar hotspot_id PK,FK
        varchar reported_by
        varchar note "tambahan"
        timestamp incident_time
    }
    weather_data {
        varchar weather_id PK
        varchar hotspot_id FK
        double latitude
        double longitude
        timestamp timestamp
        double temperature
        double humidity
        double wind_speed
        double wind_direction
        double pressure
        double precipitation
        varchar weather_condition
    }
    predictions {
        varchar prediction_id PK
        varchar hotspot_id FK
        varchar weather_id FK "boleh null"
        double spread_direction
        double spread_speed
        double estimated_area
        double estimated_time
        varchar risk_level "Low | Medium | High | Critical"
        timestamp created_at
    }
    notifications {
        varchar notification_id PK
        varchar user_id FK
        varchar hotspot_id FK
        varchar area_id FK "tambahan"
        varchar kind "tambahan: Fire | Smoke"
        int level "tambahan: 1-3"
        int eta_hours "tambahan"
        double distance_km "tambahan"
        varchar title
        text message
        timestamp created_at
        boolean is_read
    }
```

Dua tabel pendukung berdiri sendiri (tanpa relasi) sehingga tidak masuk ERD: `activity_log` (log aktivitas admin) dan `app_settings`
(pengaturan server, mis. override API key; kolom `value` selalu terenkripsi).

## 1.3 Penjelasan tiap tabel

| Tabel | Fungsi | Kolom kunci | Catatan |
|---|---|---|---|
| `users` | Data akun bersama (induk) | `user_id` PK; `email` unik | `password_hash` memakai PBKDF2 + salt, bukan teks biasa |
| `admins` | Penanda akun berperan Admin | `user_id` PK sekaligus FK ke `users` | Tidak punya kolom lain |
| `registered_users` | Penanda akun pengguna terdaftar | `user_id` PK sekaligus FK ke `users` | Induk dari lokasi tersimpan dan notifikasi |
| `monitoring_areas` | Lokasi tersimpan pengguna (mis. rumah) beserta radius peringatan | `area_id` PK; `user_id` FK ke `registered_users` | Kotak min/max lat-lon dihitung otomatis dari titik pusat dan radius |
| `hotspots` | Data bersama semua titik api (induk) | `hotspot_id` PK | Berisi koordinat, tingkat keyakinan, status, dan asal data |
| `satellite_hotspots` | Data khas titik api dari satelit | `hotspot_id` PK sekaligus FK | Nama satelit, instrumen, waktu scan |
| `manual_hotspots` | Data khas titik api laporan manual | `hotspot_id` PK sekaligus FK | Pelapor, catatan, waktu kejadian |
| `weather_data` | Cuaca di sekitar sebuah hotspot | `weather_id` PK; `hotspot_id` FK | Suhu, kelembapan, angin, tekanan, curah hujan |
| `predictions` | Hasil prediksi penyebaran api | `prediction_id` PK; `hotspot_id` FK; `weather_id` FK (boleh null) | Arah, kecepatan, luas, waktu, tingkat risiko |
| `notifications` | Peringatan untuk pengguna terdaftar | `notification_id` PK; FK ke user, hotspot, area | Jenis (api/asap), level 1-3, perkiraan jam tiba, jarak |
| `activity_log` | Riwayat aktivitas untuk halaman admin | `id` (identity) | Dicatat otomatis oleh `ActivityLogService` |
| `app_settings` | Override API key dari aplikasi | `setting_key` PK | Nilai terenkripsi (ASP.NET Data Protection) |

## 1.4 Struktur dan konsep yang dipakai

### a. Pewarisan di database: Table-Per-Type (TPT)

Hierarki kelas `Hotspot` dan `User` dipetakan dengan strategi **TPT**: satu tabel untuk induk, satu tabel untuk tiap turunan,
dan tabel turunan berbagi kunci dengan induk (PK turunan sekaligus FK ke induk).

```mermaid
flowchart TB
    subgraph kelas["Kelas C#"]
        H["Hotspot (abstract)"] --> SH["SatelliteHotspot"]
        H --> MH["ManualHotspot"]
    end
    subgraph tabel["Tabel PostgreSQL"]
        T1["hotspots<br/>hotspot_id PK<br/>latitude, longitude, confidence,<br/>brightness, status, source"]
        T2["satellite_hotspots<br/>hotspot_id PK/FK<br/>satellite_name, instrument, scan_time"]
        T3["manual_hotspots<br/>hotspot_id PK/FK<br/>reported_by, note, incident_time"]
        T1 --- T2
        T1 --- T3
    end
    H -. "dipetakan ke" .-> T1
    SH -. "dipetakan ke" .-> T2
    MH -. "dipetakan ke" .-> T3
```

Konfigurasinya satu baris per hierarki ([AppDbContext.cs](../Ignis.Api/Data/AppDbContext.cs)):

```csharp
b.Entity<Hotspot>(e =>
{
    e.UseTptMappingStrategy();           // pewarisan -> tabel terpisah
    e.ToTable("hotspots", ...);
});
b.Entity<SatelliteHotspot>().ToTable("satellite_hotspots");
b.Entity<ManualHotspot>().ToTable("manual_hotspots");
```

Hal yang sama berlaku untuk `User` → `admins` dan `registered_users`. Alasan memilih TPT dibanding satu tabel besar:
kolom khusus satelit dan manual tidak saling bercampur (tidak ada kolom yang selalu kosong), dan batasan `NOT NULL` tetap bisa dipasang pada kolom turunan.
Konsekuensinya, membaca satu hotspot membutuhkan `JOIN`; EF Core melakukannya otomatis.

### b. Relasi dan aturan hapus

| Relasi | Kardinalitas | Aksi saat induk dihapus |
|---|---|---|
| `users` → `admins` / `registered_users` | 1 : 0..1 | `CASCADE` |
| `registered_users` → `monitoring_areas` | 1 : 0..* | `CASCADE` (lokasi ikut terhapus) |
| `registered_users` → `notifications` | 1 : 0..* | `CASCADE` |
| `monitoring_areas` → `notifications` | 1 : 0..* | `CASCADE` |
| `hotspots` → `satellite_hotspots` / `manual_hotspots` | 1 : 0..1 | `CASCADE` |
| `hotspots` → `weather_data` | 1 : 0..* | `CASCADE` |
| `hotspots` → `predictions` | 1 : 0..* | `CASCADE` |
| `hotspots` → `notifications` | 1 : 0..* | `CASCADE` |
| `weather_data` → `predictions` | 0..1 : 0..* | **`SET NULL`**: prediksi tetap ada walau data cuacanya dibuang |

Relasi "memantau" antara `monitoring_areas` dan `hotspots` pada ERD awal **tidak** punya kolom FK. Ia diperlakukan sebagai relasi spasial:
sebuah hotspot "berada di area" bila koordinatnya masuk kotak min/max area, dihitung lewat `MonitoringArea.Contains()`.

### c. Aturan data yang dijaga database (constraint)

Validasi tidak hanya di kode. Database sendiri menolak data yang tidak masuk akal (lapisan pertahanan kedua):

| Constraint | Aturan |
|---|---|
| `ck_hotspots_lat` / `ck_hotspots_lon` | Lintang -90..90, bujur -180..180 |
| `ck_hotspots_confidence` | Keyakinan 0..100 |
| `ck_hotspots_source` / `ck_hotspots_status` | Nilai hanya `Satellite/Manual` dan `Active/Monitoring/Resolved` |
| `ck_users_role` | Role hanya `Admin` atau `Registered` |
| `ck_predictions_risk` | Risiko hanya `Low/Medium/High/Critical` |
| `ck_monitoring_areas_*` | Kotak area valid (min ≤ max, dalam rentang bumi), radius ≥ 0 |
| `UNIQUE (email)` | Satu email, satu akun |
| `UNIQUE (google_subject)` (parsial) | Satu akun Google, satu akun Ignis; boleh banyak yang `NULL` |
| `UNIQUE (detected_at, latitude, longitude)` (parsial, hanya `source = 'Satellite'`) | Mencegah titik api satelit yang sama masuk dua kali saat sinkronisasi |

Enum disimpan sebagai **teks** (`HasConversion<string>()`), bukan angka, supaya data mudah dibaca langsung di database.

### d. Indeks

Indeks dibuat berdasarkan query yang benar-benar dipakai aplikasi:

| Indeks | Dipakai untuk |
|---|---|
| `hotspots(detected_at)` | Daftar hotspot terbaru, filter usia data |
| `weather_data(hotspot_id, timestamp)` | Mengambil cuaca terbaru sebuah hotspot |
| `predictions(hotspot_id, created_at)` | Mengambil prediksi terbaru sebuah hotspot |
| `notifications(user_id, is_read)` | Menghitung notifikasi belum dibaca |
| `notifications(user_id, created_at)` | Daftar notifikasi terbaru pengguna |
| `monitoring_areas(user_id)` | Lokasi milik satu pengguna |
| `activity_log(created_at)` | Riwayat terbaru |

### e. Id berformat dari `SEQUENCE`

Primary key berupa teks berformat, misalnya `HS-1000` (hotspot), `U-1000` (pengguna), `AR-` (area), `NT-` (notifikasi), `WX-` (cuaca), `PR-` (prediksi).
Nomornya diambil dari `SEQUENCE` PostgreSQL lewat `nextval()` di `AppDbContext.NextIdAsync()`, sehingga dua penulis bersamaan tidak pernah mendapat nomor yang sama
(bila memakai `MAX(id)+1`, keduanya bisa bentrok). Sequence dimulai dari 1000; nomor di bawahnya disediakan untuk data demo.

```csharp
// AppDbContext.NextIdAsync (ringkas)
var sql = "SELECT nextval('" + sequence + "') AS \"Value\"";
number = await Database.SqlQueryRaw<long>(sql).SingleAsync(ct);
return $"{prefix}-{number:0000}";      // contoh: HS-1000
```

### f. Hal khusus Supabase

- **Row Level Security (RLS)** diaktifkan di semua tabel tanpa kebijakan. Supabase membuka skema `public` lewat REST publik; tanpa RLS
  siapa pun yang memegang URL proyek bisa membaca tabel. Server Ignis tetap bisa mengakses karena ia terhubung langsung sebagai pemilik tabel.
- Tabel dibuat otomatis saat backend pertama kali start (`DatabaseInitializer`); kolom baru ditambahkan otomatis di database lama.
- Skema lengkap dalam SQL murni ada di [schema.sql](../database/schema.sql) bila perlu dibuat manual.

## 1.5 Contoh penerapan

### Contoh 1: menambah hotspot manual (menyentuh 2 tabel sekaligus)

Ketika admin menyimpan hotspot manual, EF Core menyimpan satu objek `ManualHotspot` sebagai **dua baris** dalam satu transaksi:

```mermaid
sequenceDiagram
    participant FE as Frontend
    participant API as HotspotService
    participant DB as PostgreSQL
    FE->>API: POST /api/hotspots/manual (lat, lon, ...)
    API->>API: new ManualHotspot(...) - validasi domain
    API->>DB: SELECT nextval('ignis_hotspot_seq')
    DB-->>API: 1000 → "HS-1000"
    API->>DB: INSERT INTO hotspots (...)
    API->>DB: INSERT INTO manual_hotspots (...)
    API->>DB: INSERT INTO activity_log (...)
    API-->>FE: 201 Created + HotspotDto
```

Kodenya di [HotspotService.cs](../Ignis.Api/Services/HotspotService.cs):

```csharp
var hotspot = new ManualHotspot(Need(req.Latitude, "Latitude"), ...);   // validasi di entity
hotspot.AssignId(await db.NextIdAsync(IdKind.Hotspot, ct));               // Id dari sequence
db.Hotspots.Add(hotspot);
await db.SaveChangesAsync(ct);                                            // INSERT ke 2 tabel (TPT)
```

### Contoh 2: validasi berlapis untuk koordinat yang salah

Satu aturan ("lintang harus -90..90") dijaga di tiga tempat, sehingga data tidak valid tidak pernah tersimpan:

| Lapisan | Tempat | Hasil bila lintang = 200 |
|---|---|---|
| Aplikasi desktop | `HotspotFormWindow` | Pesan "Latitude harus berupa angka antara -90 dan 90." |
| Server | `Guard.Location()` di entity | HTTP 400 `{ "error": "Latitude harus ..." }` |
| Database | `ck_hotspots_lat` | Menolak `INSERT` walau kode di atas dilewati |

### Contoh 3: pencabutan token lewat kolom `token_version`

Setiap JWT memuat nomor `ver`. Pada tiap request, server membandingkannya dengan `users.token_version`. Logout, ganti password, nonaktifkan akun, atau ganti role
cukup menaikkan angka itu (`UPDATE users SET token_version = token_version + 1`), dan **semua token lama langsung tidak berlaku** tanpa perlu menyimpan daftar token. Penjelasan penuh di [autentikasi.md](autentikasi.md).

### Contoh 4: deduplikasi sinkronisasi satelit

Setiap sinkronisasi menarik ratusan titik api dari NASA FIRMS, dan sebagian sudah pernah masuk. Indeks unik parsial
`(detected_at, latitude, longitude) WHERE source = 'Satellite'` membuat database menolak duplikat, dan `HotspotService.ImportSatelliteAsync`
juga menyaringnya lebih dulu (koordinat dibulatkan 5 desimal ≈ 1 meter) supaya satu duplikat tidak menggagalkan seluruh impor.

## 1.6 Selisih dengan ERD rancangan awal

| Selisih | Alasan |
|---|---|
| `users.is_active`, `token_version`, `google_subject` | Fitur aktif/nonaktif pengguna, pencabutan sesi, dan login Google |
| `manual_hotspots.note` | Form hotspot manual punya kolom catatan |
| `monitoring_areas.latitude/longitude` | Titik pusat lokasi tersimpan (rumah) selain kotak min/max |
| `notifications.area_id, kind, level, eta_hours, distance_km` | Notifikasi dampak api/asap hasil simulasi |
| Tabel `activity_log`, `app_settings` | Riwayat aktivitas dan pengaturan server |
| Tabel `user` diberi nama `users` | `user` adalah kata cadangan di PostgreSQL |
| Relasi `monitoring_areas` ↔ `hotspots` tanpa FK | Relasi spasial, dihitung lewat koordinat |

---

# Bagian 2. Implementasi OOP

Domain Ignis dimodelkan dengan kelas-kelas di [Ignis.Api/Domain](../Ignis.Api/Domain). Aturan bisnis ditaruh **di dalam entity** (bukan tersebar di endpoint),
sehingga objek yang tidak valid tidak mungkin dibuat. Layer di atasnya (service dan endpoint) hanya mengorkestrasi.

```mermaid
flowchart LR
    EP["Endpoints<br/>(menerima HTTP)"] --> SV["Services<br/>(alur kerja)"] --> EN["Domain / Entity<br/>(aturan bisnis)"] --> EF["AppDbContext<br/>(EF Core)"] --> DB[("PostgreSQL")]
```

## 2.1 Class diagram

### a. Domain (entity)

Hanya anggota yang penting untuk memahami konsep yang ditampilkan. `+` publik, `#` protected, `-` private; `*` = abstrak.

```mermaid
classDiagram
    direction TB

    class Hotspot {
        <<abstract>>
        +string Id
        +HotspotSource Source
        +double Latitude
        +double Longitude
        +DateTime DetectedAt
        +double Confidence
        +double Brightness
        +HotspotStatus Status
        +AssignId(id) void
        +ChangeStatus(status) void
        +GetLocation() Coordinate
        #ApplyMeasurement(lat, lon, conf, time) void
        +IsEditable bool*
        +GetDetails() string*
    }
    class SatelliteHotspot {
        +string SatelliteName
        +string Instrument
        +DateTime ScanTime
        +IsEditable bool
        +GetDetails() string
    }
    class ManualHotspot {
        +string ReportedBy
        +string Note
        +DateTime IncidentTime
        +UpdateReport(...) void
        +IsEditable bool
        +GetDetails() string
    }

    class User {
        <<abstract>>
        +string Id
        +string Name
        +string Email
        +string PasswordHash
        +Role Role
        +bool IsActive
        +int TokenVersion
        +string GoogleSubject
        +Activate() void
        +Deactivate() void
        +RevokeTokens() void
        +ChangePasswordHash(hash) void
        +ConvertTo(role) User
        +CanManageHotspots bool*
    }
    class Admin {
        +CanManageHotspots bool
    }
    class RegisteredUser {
        +CanManageHotspots bool
    }

    class MonitoringArea {
        +string Id
        +string UserId
        +string Name
        +double Latitude
        +double Longitude
        +double Radius
        +Update(name, lat, lon, radius) void
        +Contains(lat, lon) bool
    }
    class Notification {
        +string Id
        +string UserId
        +string HotspotId
        +NotificationKind Kind
        +int Level
        +int EtaHours
        +bool IsRead
        +MarkAsRead() void
    }
    class WeatherData {
        +string HotspotId
        +double Temperature
        +double Humidity
        +double WindSpeed
        +double WindDirection
        +GetWindVector() Vector
    }
    class Prediction {
        +string HotspotId
        +string WeatherId
        +double SpeedKmH
        +double AreaHa
        +RiskLevel Risk
    }

    class Coordinate {
        <<value object>>
        +double Latitude
        +double Longitude
    }
    class Vector {
        <<value object>>
        +double Magnitude
        +double DirectionDegrees
    }
    class Guard {
        <<static, internal>>
        +Location(lat, lon) void
        +Confidence(value) void
        +NotBlank(text, message) void
    }
    class DomainException {
        +string Message
    }

    Hotspot <|-- SatelliteHotspot
    Hotspot <|-- ManualHotspot
    User <|-- Admin
    User <|-- RegisteredUser

    RegisteredUser "1" --> "0..*" MonitoringArea : membuat
    RegisteredUser "1" --> "0..*" Notification : menerima
    MonitoringArea "1" --> "0..*" Notification : area terancam
    Hotspot "1" --> "0..*" Notification : menghasilkan
    Hotspot "1" --> "0..*" WeatherData : memiliki
    Hotspot "1" --> "0..*" Prediction : dasar prediksi
    WeatherData "0..1" --> "0..*" Prediction : dipakai

    Hotspot ..> Guard : validasi
    ManualHotspot ..> Guard
    MonitoringArea ..> Guard
    Notification ..> Guard
    Guard ..> DomainException : melempar
    Hotspot ..> Coordinate
    WeatherData ..> Vector
```

### b. Server: service, integrasi, dan dependensi

```mermaid
classDiagram
    direction LR

    class HotspotEndpoints
    class AuthEndpoints
    class HotspotService {
        +GetAllAsync(source, status)
        +AddManualAsync(request)
        +UpdateManualAsync(id, request)
        +DeleteAsync(id)
        +ImportSatelliteAsync(hotspots)
    }
    class AuthService {
        +RegisterAsync(request)
        +LoginAsync(request)
        +LoginWithGoogleAsync(request)
        +LogoutAsync(userId)
        +ChangePasswordAsync(...)
    }
    class PredictionService {
        +PredictAsync(hotspot)
        +GetWeatherAsync(hotspot)
    }
    class NotificationService {
        +EvaluateAllAsync()
        +EvaluateHotspotAsync(id)
    }
    class SyncService {
        +RunAsync()
    }
    class FwiPredictionModel {
        +Predict(hotspot, weather) Prediction
    }
    class FireSpreadSimulator {
        +Run(hotspot, weather, hours) SimulationResult
    }
    class TokenService {
        +CreateToken(user)
    }
    class Passwords {
        <<static>>
        +Hash(password)
        +Verify(hash, password)
    }
    class IGoogleIdTokenVerifier {
        <<interface>>
        +VerifyAsync(idToken, clientId) GoogleIdentity
    }
    class GoogleLibraryVerifier
    class GoogleOAuthClient
    class FirmsClient
    class WeatherClient
    class AppDbContext {
        +NextIdAsync(kind) string
    }

    HotspotEndpoints --> HotspotService
    HotspotEndpoints --> PredictionService
    HotspotEndpoints --> FireSpreadSimulator
    AuthEndpoints --> AuthService

    HotspotService --> AppDbContext
    AuthService --> AppDbContext
    AuthService --> TokenService
    AuthService --> GoogleOAuthClient
    AuthService ..> Passwords
    PredictionService --> WeatherClient
    PredictionService --> FwiPredictionModel
    NotificationService --> PredictionService
    NotificationService --> FireSpreadSimulator
    SyncService --> FirmsClient
    SyncService --> HotspotService
    SyncService --> NotificationService
    GoogleOAuthClient --> IGoogleIdTokenVerifier
    IGoogleIdTokenVerifier <|.. GoogleLibraryVerifier : implementasi
```

### c. Desktop (Frontend, pola MVVM)

```mermaid
classDiagram
    direction LR
    class ObservableObject {
        <<CommunityToolkit.Mvvm>>
    }
    class MainWindowViewModel
    class LoginFormViewModel
    class RegisterViewModel
    class HotspotRow {
        +HotspotDto Dto
        +bool IsSelected
        +bool IsManual
    }
    class IDialogService {
        <<interface>>
        +ShowMessage(msg)
        +Confirm(msg, title) bool
    }
    class DialogService
    class IgnisApiClient {
        +LoginAsync(email, password)
        +GetHotspotsAsync()
        +AddManualHotspotAsync(request)
    }
    class AdminWorkspace

    ObservableObject <|-- MainWindowViewModel
    ObservableObject <|-- LoginFormViewModel
    ObservableObject <|-- RegisterViewModel
    ObservableObject <|-- HotspotRow
    IDialogService <|.. DialogService
    MainWindowViewModel --> IgnisApiClient
    MainWindowViewModel --> IDialogService
    LoginFormViewModel --> IgnisApiClient
    AdminWorkspace --> IgnisApiClient
```

## 2.2 Empat pilar OOP

Ringkasannya:

| Pilar | Bentuk di proyek | Contoh utama | File |
|---|---|---|---|
| **Enkapsulasi** | Properti `private set`, validasi di konstruktor dan method | `Hotspot`, `User`, `MonitoringArea` | [Hotspot.cs](../Ignis.Api/Domain/Hotspot.cs), [User.cs](../Ignis.Api/Domain/User.cs) |
| **Pewarisan** | Kelas abstrak dengan dua turunan | `Hotspot` → `SatelliteHotspot`, `ManualHotspot`; `User` → `Admin`, `RegisteredUser` | [Hotspot.cs](../Ignis.Api/Domain/Hotspot.cs), [User.cs](../Ignis.Api/Domain/User.cs) |
| **Polimorfisme** | Anggota `abstract` yang di-`override` tiap turunan | `IsEditable`, `GetDetails()`, `CanManageHotspots` | sama |
| **Abstraksi** | Kelas abstrak dan interface yang menyembunyikan detail | `Hotspot`, `IGoogleIdTokenVerifier`, `IDialogService` | [GoogleOAuthClient.cs](../Ignis.Api/Integrations/GoogleOAuthClient.cs), [IDialogService.cs](../Ignis.Frontend/Navigation/IDialogService.cs) |

### Pilar 1: Enkapsulasi

**Konsep.** Data disembunyikan di dalam objek; dunia luar hanya boleh mengubahnya lewat method yang menjaga aturan (invarian).

**Penerapan.**
- Semua properti entity memakai `private set` (atau `protected set`). Tidak ada kode luar yang bisa mengisi `Latitude = 999`.
- Validasi diletakkan di konstruktor dan method pengubah, dipusatkan di kelas `Guard` agar pesan konsisten.
- Perubahan bersifat atomik: `UpdateReport` memvalidasi **semua** input lebih dulu, baru mengubah state, sehingga tidak ada perubahan setengah jalan.
- Operasi dengan efek samping dibungkus method bernama jelas, bukan setter bebas.

```csharp
// Hotspot.cs: properti hanya bisa diubah dari dalam kelas
public double Latitude { get; private set; }
public double Confidence { get; private set; }

// Id hanya boleh ditetapkan sekali
public void AssignId(string id)
{
    if (!string.IsNullOrEmpty(Id)) throw new DomainException("Id hotspot sudah ditetapkan.");
    Guard.NotBlank(id, "Id hotspot tidak boleh kosong.");
    Id = id;
}
```

```csharp
// DomainException.cs: aturan dipusatkan di satu tempat
internal static class Guard
{
    public static void Location(double latitude, double longitude)
    {
        if (double.IsNaN(latitude) || latitude < -90 || latitude > 90)
            throw new DomainException("Latitude harus berupa angka antara -90 dan 90.");
        ...
    }
}
```

```csharp
// ManualHotspot.UpdateReport: validasi dulu, ubah kemudian
Guard.NotBlank(reportedBy, "Pelapor / sumber laporan wajib diisi.");
ApplyMeasurement(latitude, longitude, confidence, incidentTime);   // melempar bila tidak valid
ChangeStatus(status);
ReportedBy = reportedBy.Trim();
```

Contoh enkapsulasi lain pada `User`: `Deactivate()` tidak hanya mengubah `IsActive` tetapi juga memanggil `RevokeTokens()`.
Pemanggil tidak bisa lupa mencabut sesi, karena kedua langkah itu satu kesatuan:

```csharp
public void Deactivate() { IsActive = false; RevokeTokens(); }
```

`MonitoringArea` juga menyembunyikan perhitungan turunan: kotak min/max lintang-bujur **tidak bisa diisi dari luar**, hanya dihitung dari titik pusat dan radius di dalam `Apply()`.

Pelanggaran aturan dilaporkan sebagai `DomainException`, yang diterjemahkan middleware ([ErrorHandling.cs](../Ignis.Api/Support/ErrorHandling.cs)) menjadi HTTP 400 dengan pesan yang bisa dibaca pengguna.

### Pilar 2: Pewarisan (Inheritance)

**Konsep.** Kelas turunan mewarisi data dan perilaku kelas induk, lalu menambahkan hal yang khas.

**Penerapan.** `Hotspot` dan `User` adalah kelas induk abstrak. Konstruktor turunan memanggil konstruktor induk lewat `: base(...)`, sehingga validasi lokasi dan keyakinan tidak ditulis ulang.

```mermaid
classDiagram
    class Hotspot {
        <<abstract>>
        Id, Latitude, Longitude
        Confidence, Brightness, Status
        AssignId() ChangeStatus() GetLocation()
    }
    Hotspot <|-- SatelliteHotspot : + SatelliteName, Instrument, ScanTime
    Hotspot <|-- ManualHotspot : + ReportedBy, Note, IncidentTime, UpdateReport()
```

| | `Hotspot` (induk) | `SatelliteHotspot` | `ManualHotspot` |
|---|---|---|---|
| Data milik sendiri | `Id`, `Latitude`, `Longitude`, `Confidence`, `Brightness`, `DetectedAt`, `Status` | `SatelliteName`, `Instrument`, `ScanTime` | `ReportedBy`, `Note`, `IncidentTime` |
| Method milik sendiri | `AssignId()`, `ChangeStatus()`, `GetLocation()` | (tidak ada) | `UpdateReport()` |

```csharp
// ManualHotspot memakai konstruktor induk, validasi lokasi dan keyakinan ikut otomatis
public ManualHotspot(double latitude, double longitude, double confidence, DateTime incidentTime,
                     string reportedBy, string? note = null, HotspotStatus status = HotspotStatus.Active)
    : base(HotspotSource.Manual, latitude, longitude, confidence, 0, incidentTime, status)
{
    Guard.NotBlank(reportedBy, "Pelapor / sumber laporan wajib diisi.");
    ...
}
```

Pola yang sama pada pengguna: `User` → `Admin` dan `RegisteredUser`. Pewarisan ini ikut terbawa ke database sebagai TPT (lihat [1.4a](#a-pewarisan-di-database-table-per-type-tpt)).

**Manfaat.** Satelit dan manual sama-sama "titik api". Tanpa pewarisan, validasi lintang-bujur, status, dan lokasi harus ditulis dua kali.
Bagian lain sistem (peta, cuaca, prediksi, simulasi) cukup memakai tipe `Hotspot` tanpa peduli asalnya.

Catatan: pewarisan di sini hanya satu tingkat. Itu sengaja, karena hierarki yang dalam membuat perubahan di induk berdampak luas.

### Pilar 3: Polimorfisme

**Konsep.** Satu panggilan yang sama menghasilkan perilaku berbeda, tergantung tipe objek sebenarnya saat program berjalan.

**Penerapan.** Induk mendeklarasikan anggota `abstract`; tiap turunan mengisinya dengan `override`.

```csharp
// Hotspot (induk): hanya menjanjikan
public abstract bool IsEditable { get; }
public abstract string GetDetails();

// SatelliteHotspot: data dari API, tidak boleh diubah admin
public override bool IsEditable => false;
public override string GetDetails() => $"Satelit ({SatelliteName} · {Instrument})";

// ManualHotspot: laporan manual, boleh diubah
public override bool IsEditable => true;
public override string GetDetails() => $"Manual ({ReportedBy})";
```

Pemakainya tidak perlu mengecek tipe dengan `if (x is ManualHotspot)`:

```csharp
// HotspotService.DeleteAsync: berlaku untuk hotspot apa pun
var existing = await db.Hotspots.FirstOrDefaultAsync(h => h.Id == id, ct);
if (!existing.IsEditable)   // satelit → false, manual → true
    throw new DomainException("Hanya hotspot manual yang dapat dihapus.");
```

```mermaid
sequenceDiagram
    participant S as HotspotService
    participant H as Hotspot (tipe dasar)
    participant SAT as SatelliteHotspot
    participant MAN as ManualHotspot
    S->>H: IsEditable?
    alt objeknya SatelliteHotspot
        H->>SAT: dispatch dinamis
        SAT-->>S: false (hapus ditolak)
    else objeknya ManualHotspot
        H->>MAN: dispatch dinamis
        MAN-->>S: true (hapus diproses)
    end
```

Polimorfisme yang sama pada `User`: `CanManageHotspots` bernilai `true` untuk `Admin` dan `false` untuk `RegisteredUser`. Dan pada `Hotspot.GetDetails()`,
yang dipakai `Mappings.ToDto()` untuk mengisi teks sumber data tanpa peduli jenisnya.

**Manfaat.** Menambah jenis hotspot baru (misalnya "drone") cukup membuat satu kelas turunan baru; `HotspotService` tidak perlu diubah.

### Pilar 4: Abstraksi

**Konsep.** Menonjolkan "apa yang dilakukan" dan menyembunyikan "bagaimana caranya".

**Penerapan di proyek ini ada tiga bentuk:**

1. **Kelas abstrak** `Hotspot` dan `User`: mendefinisikan kerangka umum, tidak bisa dibuat langsung (`new Hotspot()` tidak sah), hanya turunannya.
2. **Interface** `IGoogleIdTokenVerifier`: kontrak "verifikasi token Google". Implementasi aslinya (`GoogleLibraryVerifier`) memakai pustaka resmi Google dan butuh internet.
   Karena `GoogleOAuthClient` hanya bergantung pada interface, tes bisa menyuntikkan verifier palsu dan menguji logika tautan akun tanpa jaringan.
3. **Interface** `IDialogService` di desktop: ViewModel meminta "tampilkan konfirmasi" tanpa tahu bahwa ia dirender sebagai `MessageBox` WPF.

```csharp
// GoogleOAuthClient.cs
public interface IGoogleIdTokenVerifier
{
    Task<GoogleIdentity> VerifyAsync(string idToken, string clientId, CancellationToken ct = default);
}
public sealed class GoogleLibraryVerifier : IGoogleIdTokenVerifier { ... }   // implementasi sungguhan

// Program.cs: pilihan implementasi didaftarkan di satu tempat
builder.Services.AddSingleton<IGoogleIdTokenVerifier, GoogleLibraryVerifier>();
```

Abstraksi juga muncul sebagai **pemisahan tanggung jawab**: `AuthService` menyembunyikan detail login (hash, throttle, token) di balik `LoginAsync()`;
`SyncService.RunAsync()` menyembunyikan alur "ambil FIRMS → simpan → ambil cuaca → evaluasi notifikasi".

## 2.3 Konsep pendukung

### Value object dan `record`

`Coordinate` dan `Vector` adalah `readonly record struct`: tak bisa diubah (*immutable*), dibandingkan berdasarkan nilai, dan ringan.
Semua DTO di `Ignis.Shared` berupa `record`, sehingga data yang dikirim antar-lapisan tidak bisa berubah di tengah jalan.

```csharp
public readonly record struct Coordinate(double Latitude, double Longitude);
```

### Komposisi dan injeksi dependensi (DI)

Service tidak membuat sendiri objek yang dibutuhkannya; objek itu **disuntikkan** lewat konstruktor (*constructor injection*).
Ini mengurangi keterikatan antar-kelas dan memudahkan pengujian.

```csharp
public sealed class HotspotService(AppDbContext db, ActivityLogService log) { ... }
public sealed class PredictionService(AppDbContext db, WeatherClient weather, FwiPredictionModel model, ...) { ... }
```

Pendaftarannya di [Program.cs](../Ignis.Api/Program.cs): `AddScoped` (satu instance per request HTTP, untuk service yang memakai database),
`AddSingleton` (satu untuk seluruh aplikasi, untuk model dan konfigurasi), dan `AddHttpClient` (klien HTTP terkelola untuk FIRMS dan OpenWeather).
Desktop memakai mekanisme yang sama di [App.xaml.cs](../Ignis.Frontend/App.xaml.cs).

### Single Responsibility

Tiap kelas punya satu tugas yang jelas:

| Kelas | Tugas tunggal |
|---|---|
| `Hotspot*`, `User*`, `MonitoringArea` | Menjaga aturan data domain |
| `HotspotService` | Alur tambah/ubah/hapus/impor hotspot |
| `FwiPredictionModel` | Menghitung prediksi dari cuaca (tanpa akses database) |
| `FireSpreadSimulator` | Mensimulasikan penyebaran api per jam |
| `FirmsClient`, `WeatherClient` | Bicara dengan layanan eksternal |
| `Endpoints/*` | Menerjemahkan HTTP ke pemanggilan service |

### Penanganan error berbasis exception

Hierarki exception khusus memisahkan jenis kesalahan: `DomainException` → HTTP 400, `AuthException` → 401, `TooManyAttemptsException` → 429 (+ `Retry-After`),
`IntegrationException` untuk kegagalan layanan eksternal. Satu middleware menerjemahkannya, sehingga kode service cukup `throw`.

### Pola MVVM di desktop

`MainWindowViewModel`, `LoginFormViewModel`, dan `HotspotRow` mewarisi `ObservableObject` (CommunityToolkit.Mvvm) sehingga perubahan properti otomatis memperbarui tampilan.
`HotspotRow` membungkus `HotspotDto` (pola *wrapper*/adapter) dan menambahkan properti khusus tampilan, misalnya `IsSelected` untuk pilihan ganda.

## 2.4 Contoh alur lengkap: tambah hotspot manual

Satu fitur ini memperlihatkan keempat pilar dan database bekerja bersama.

```mermaid
sequenceDiagram
    actor A as Admin
    participant FE as HotspotFormWindow (WPF)
    participant API as HotspotEndpoints
    participant SV as HotspotService
    participant EN as ManualHotspot (entity)
    participant DB as PostgreSQL

    A->>FE: isi form, klik Simpan
    FE->>FE: validasi awal (angka, rentang)
    FE->>API: POST /api/hotspots/manual (JWT Admin)
    API->>API: otorisasi policy "Admin"
    API->>SV: AddManualAsync(request)
    SV->>EN: new ManualHotspot(...)
    Note over EN: Enkapsulasi: Guard memvalidasi,<br/>konstruktor induk dipanggil (Pewarisan)
    EN-->>SV: objek valid (atau DomainException → 400)
    SV->>DB: nextval + INSERT hotspots + manual_hotspots
    SV-->>API: ManualHotspot
    API-->>FE: 201 + HotspotDto (ToDto memakai GetDetails: Polimorfisme)
    FE-->>A: daftar dan peta diperbarui
```

| Langkah | Pilar / konsep yang terlihat |
|---|---|
| Endpoint hanya memanggil service | Abstraksi dan pemisahan tanggung jawab |
| `new ManualHotspot(...)` melempar bila lintang salah | Enkapsulasi (invarian dijaga entity) |
| Konstruktor memanggil `base(...)` | Pewarisan |
| `ToDto()` memakai `GetDetails()` dan `IsEditable` | Polimorfisme |
| `db.Hotspots.Add()` + `SaveChanges()` menulis dua tabel | Pewarisan terbawa ke database (TPT) |
| `HotspotService` menerima `AppDbContext` dari konstruktor | Injeksi dependensi |

## 2.5 Batasan yang perlu diketahui

Agar penilaian jujur terhadap apa yang ada:

- **`WeatherData` dan `Prediction` adalah kelas data biasa** (properti `get; set` publik, tanpa validasi di dalamnya). Berbeda dengan `Hotspot` atau `User`,
  keduanya tidak menerapkan enkapsulasi penuh karena nilainya dihasilkan oleh model dan klien cuaca, bukan input pengguna.
- **Tidak ada lapisan *repository* terpisah.** Service memakai `AppDbContext` langsung, sebab `DbContext` EF Core sudah berperan sebagai unit of work dan repository.
  Konsekuensinya, service terikat ke EF Core.
- **Interface hanya dipakai di titik yang benar-benar butuh pertukaran implementasi** (`IGoogleIdTokenVerifier`, `IDialogService`), tidak untuk setiap kelas.
- **Pewarisan hanya satu tingkat**, dan komposisi dipilih daripada pewarisan untuk berbagi kode antar-service.
- `User.ConvertTo()` membuat objek baru saat role berubah (bukan mengubah tipe objek yang sama), karena `Admin` dan `RegisteredUser` adalah tipe dan tabel yang berbeda;
  konsekuensinya baris lama diganti baris baru dengan Id yang sama.

## 2.6 Peta file

| Topik | File |
|---|---|
| Entity dan aturan domain | [Hotspot.cs](../Ignis.Api/Domain/Hotspot.cs), [User.cs](../Ignis.Api/Domain/User.cs), [MonitoringArea.cs](../Ignis.Api/Domain/MonitoringArea.cs), [Notification.cs](../Ignis.Api/Domain/Notification.cs), [DomainException.cs](../Ignis.Api/Domain/DomainException.cs) |
| Pemetaan database (EF Core) | [AppDbContext.cs](../Ignis.Api/Data/AppDbContext.cs), [DatabaseInitializer.cs](../Ignis.Api/Data/DatabaseInitializer.cs) |
| Service | [HotspotService.cs](../Ignis.Api/Services/HotspotService.cs), [AuthService.cs](../Ignis.Api/Services/AuthService.cs), [PredictionService.cs](../Ignis.Api/Services/PredictionService.cs), [NotificationService.cs](../Ignis.Api/Services/NotificationService.cs) |
| Interface dan integrasi | [GoogleOAuthClient.cs](../Ignis.Api/Integrations/GoogleOAuthClient.cs), [FirmsClient.cs](../Ignis.Api/Integrations/FirmsClient.cs), [WeatherClient.cs](../Ignis.Api/Integrations/WeatherClient.cs) |
| Konfigurasi dan DI | [Program.cs](../Ignis.Api/Program.cs), [DatabaseTarget.cs](../Ignis.Api/Support/DatabaseTarget.cs) |
| Desktop | [App.xaml.cs](../Ignis.Frontend/App.xaml.cs), [IDialogService.cs](../Ignis.Frontend/Navigation/IDialogService.cs), [Rows.cs](../Ignis.Frontend/Models/Admin/Rows.cs) |
| Skema SQL | [schema.sql](../database/schema.sql) |
| Tes | [Ignis.Tests](../Ignis.Tests) |
