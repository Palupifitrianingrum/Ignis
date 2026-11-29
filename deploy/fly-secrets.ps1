# Mengirim rahasia dari .env ke Fly.io (hanya yang dibutuhkan server). Nilainya tidak pernah ditampilkan.
# Pakai:  powershell -File deploy\fly-secrets.ps1          (dari root repo, setelah `fly launch --no-deploy`)
$wanted = 'Supabase__DbUrl','Jwt__Key','Admin__Email','Admin__Password','Admin__Name',
          'Google__ClientId','Google__ClientSecret','Integrations__FirmsKey','Integrations__WeatherKey'
if (-not (Test-Path .env)) { throw ".env tidak ditemukan. Jalankan dari root repo." }
$pairs = @()
foreach ($line in Get-Content .env) {
    if ($line -match '^\s*([^#=\s]+)\s*=\s*(.*)$' -and $wanted -contains $Matches[1]) {
        $value = $Matches[2].Trim().Trim('"')
        if ($value) { $pairs += "$($Matches[1])=$value" }
    }
}
if (-not ($pairs | Where-Object { $_ -like 'Supabase__DbUrl=*' })) { throw "Supabase__DbUrl kosong di .env." }
if (-not ($pairs | Where-Object { $_ -like 'Jwt__Key=*' }))       { throw "Jwt__Key kosong di .env." }
Write-Host "Mengirim $($pairs.Count) rahasia ke Fly: $(($pairs | ForEach-Object { $_.Split('=')[0] }) -join ', ')"
fly secrets set @pairs
