# Dung lai ChotLive tren may Windows 10/11 tu mot goi chotlive-goi-*.tar.gz. Xem docs\chuyen-may-chu.md, muc "Chay tren may Windows".
# Server chay tu thu muc -ThuMuc (mac dinh C:\ChotLive): code, du lieu (data\), cau hinh (.env), tu chay khi dang nhap Windows.
#
#   Kiem tra goi : powershell -ExecutionPolicy Bypass -File khoi-phuc-windows.ps1 -Goi C:\duong\dan\chotlive-goi-....tar.gz -KiemTra
#   Cai va chay  : powershell -ExecutionPolicy Bypass -File khoi-phuc-windows.ps1 -Goi C:\...\chotlive-goi-....tar.gz -DiaChi tailscale
#     -DiaChi tailscale     mo ra internet bang Tailscale Funnel (cai app Tailscale va dang nhap truoc)
#     -DiaChi https://...   dia chi ban da tu tro ve may nay (vi du Cloudflare Tunnel tro toi http://localhost:3000)
#     -DiaChi noi-bo        chi mo duoc tren chinh may nay (http://localhost:3000), de thu
#   Tuy chon:
#     -ThuNghiem    ban thu: bo token Viettel Post, bot Telegram, sao luu Drive, khong noi lai live (khong dung toi may that)
#     -GhiDe        may da co ChotLive o -ThuMuc: van cai, ban cu doi sang <ThuMuc>.truoc-khoi-phuc-<gio>
#     -CsdlMoi F    dung CSDL F (susu-....db) thay cho CSDL trong goi, khi co ban moi hon goi.
#                   F it don hon CSDL trong goi (co the cu hon goi) thi dung lai, tru khi them -ChapNhanItDon.
#     -KhongTuChay  khong cai tac vu tu chay khi dang nhap; chay server nen mot lan de kiem tra
#     -GiuCheDoNgu  khong doi cai dat ngu cua may
#     -ThuMuc, -Port
param(
  [Parameter(Mandatory = $true)][string]$Goi,
  [string]$DiaChi = '',
  [string]$ThuMuc = 'C:\ChotLive',
  [int]$Port = 3000,
  [string]$CsdlMoi = '',
  [switch]$KiemTra,
  [switch]$ThuNghiem,
  [switch]$GhiDe,
  [switch]$KhongTuChay,
  [switch]$GiuCheDoNgu,
  [switch]$ChapNhanItDon
)
$ErrorActionPreference = 'Stop'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$Utf8 = New-Object Text.UTF8Encoding($false)

function Say($t) { Write-Host "==> $t" }
function Fail($t) { throw $t }

# Chay chuong trinh ngoai (node, npm, tar...). PowerShell 5.1 coi moi dong chuong trinh ngoai ghi ra stderr la loi:
# tam ha muc loi, gom stderr vao ket qua. Ma thoat van o $LASTEXITCODE. Khong truyen tham so co dau " (PS 5.1 lam mat).
function Invoke-Exe {
  param([string]$Exe, [string[]]$ArgList = @(), [switch]$DropStderr)
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    if ($DropStderr) { $out = & $Exe @ArgList 2>$null } else { $out = & $Exe @ArgList 2>&1 }
  } finally { $ErrorActionPreference = $old }
  @($out | ForEach-Object { "$_" })
}
function Show($lines) { foreach ($l in @($lines)) { if ($null -ne $l) { Write-Host $l } } }

function Find-Node {
  $cands = @()
  $c = Get-Command node -ErrorAction SilentlyContinue
  if ($c) { $cands += $c.Source }
  $cands += (Join-Path $env:ProgramFiles 'nodejs\node.exe')
  foreach ($n in $cands) {
    if ($n -and (Test-Path $n)) {
      $v = (Invoke-Exe $n @('--version') -DropStderr) -join ''
      if ($v -match '^v(\d+)\.(\d+)\.') {
        $a = [int]$Matches[1]; $b = [int]$Matches[2]
        if ($a -gt 22 -or ($a -eq 22 -and $b -ge 13)) { return $n }
      }
    }
  }
  return $null
}

# Kiem tra goi: du file, ma kiem tra khop, CSDL nguyen ven, khoa mo duoc token Viettel Post. Khong in token hay khoa.
$CheckJs = @'
const fs = require("fs"), path = require("path"), crypto = require("crypto"), util = require("util");
const { DatabaseSync } = require("node:sqlite");
const dir = process.argv[2];
const db = new DatabaseSync(path.join(dir, "data/susu.db"), { readOnly: true });
if (db.prepare("PRAGMA integrity_check").get().integrity_check !== "ok") { console.error("LOI: CSDL trong goi bi hong."); process.exit(1); }
const users = db.prepare("SELECT count(*) AS n FROM users").get().n;
db.close();
const text = fs.readFileSync(path.join(dir, "etc/chotlive.env"), "utf8").replace(/\r/g, "");
const env = {};
for (const line of text.split("\n")) { const m = line.match(/^([A-Za-z0-9_]+)=(.*)$/); if (m) env[m[1]] = m[2].trim(); }
if (util.parseEnv) {
  const parsed = util.parseEnv(text);
  const odd = Object.keys(env).filter((k) => parsed[k] !== env[k]);
  if (odd.length) console.log(`    CANH BAO: gia tri cua ${odd.join(", ")} co ky tu dac biet, co the bi doc sai.`);
}
const sha = (s) => crypto.createHash("sha256").update(String(s)).digest();
const keys = [];
if (env.VTP_SECRET_KEY) keys.push(sha(env.VTP_SECRET_KEY));
try { const f = fs.readFileSync(path.join(dir, "data/vtp-secret.key"), "utf8").trim(); if (f) keys.push(sha(f)); } catch {}
const opens = (v) => {
  const raw = Buffer.from(v.slice(7), "base64");
  return keys.some((k) => {
    try { const d = crypto.createDecipheriv("aes-256-gcm", k, raw.subarray(0, 12)); d.setAuthTag(raw.subarray(12, 28)); d.update(raw.subarray(28)); d.final(); return true; }
    catch { return false; }
  });
};
let total = 0, good = 0;
const file = path.join(dir, "data/vtp-connections.json");
if (fs.existsSync(file)) {
  for (const conn of Object.values(JSON.parse(fs.readFileSync(file, "utf8")) || {})) {
    for (const f of ["siteToken", "partnerToken"]) {
      const v = conn && conn[f];
      if (typeof v !== "string" || !v) continue;
      total++;
      if (!v.startsWith("enc:v1:") || opens(v)) good++;
    }
  }
}
console.log(`    Tai khoan: ${users}`);
console.log(`    Token Viettel Post mo duoc bang khoa trong goi: ${good}/${total}`);
if (good < total) { console.error("LOI: khoa VTP_SECRET_KEY trong goi khong mo duoc token. Khoi phuc bang goi nay thi cac shop phai dan lai token Viettel Post."); process.exit(2); }
'@

$DbInfoJs = @'
const { DatabaseSync } = require("node:sqlite");
const info = (f) => {
  const db = new DatabaseSync(f, { readOnly: true });
  if (db.prepare("PRAGMA integrity_check").get().integrity_check !== "ok") throw new Error(f + " bi hong");
  const n = (t) => { try { return db.prepare(`SELECT count(*) AS n FROM "${t}"`).get().n; } catch { return "?"; } };
  const r = { text: `${n("users")} tai khoan, ${n("orders")} don, ${n("customers")} khach`, orders: n("orders") };
  db.close();
  return r;
};
let a, b;
try { a = info(process.argv[2]); b = info(process.argv[3]); } catch (e) { console.error("LOI: " + e.message); process.exit(1); }
console.log(`    CSDL trong goi: ${a.text}`);
console.log(`    CSDL moi:       ${b.text}`);
if (typeof a.orders === "number" && typeof b.orders === "number" && b.orders < a.orders && process.env.CHAP_NHAN_IT_DON !== "1") {
  console.error(`LOI: CSDL moi co it don hon CSDL trong goi (${b.orders} < ${a.orders}): nhieu kha nang no CU hon goi. Chi dung -CsdlMoi khi no moi hon goi. Chac chan van dung (vi du da xoa bot don) thi them -ChapNhanItDon.`);
  process.exit(3);
}
'@

$LivesOffJs = @'
const { DatabaseSync } = require("node:sqlite");
const db = new DatabaseSync(process.argv[2]);
const has = db.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'live_sessions'").get();
if (has) db.exec("UPDATE live_sessions SET data = json_set(data, '$.isLive', json('false')) WHERE json_extract(data, '$.isLive')");
db.close();
'@

function Test-Healthy {
  for ($i = 0; $i -lt 30; $i++) {
    try {
      $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 3 "http://127.0.0.1:$Port/healthz"
      if ($r.StatusCode -eq 200) { return $true }
    } catch {}
    Start-Sleep -Seconds 2
  }
  return $false
}

function Lock-Down($path, [switch]$Folder) {
  # Chi tai khoan nay, SYSTEM va Administrators doc duoc (du lieu va cau hinh co bi mat).
  $me = "$env:USERDOMAIN\$env:USERNAME"
  $inherit = if ($Folder) { '(OI)(CI)' } else { '' }
  $null = Invoke-Exe icacls @($path, '/inheritance:r', '/grant:r', "${me}:${inherit}F", "*S-1-5-18:${inherit}F", "*S-1-5-32-544:${inherit}F")
  if ($LASTEXITCODE -ne 0) { Write-Warning "Khong khoa duoc quyen doc $path." }
}

$T = Join-Path $env:TEMP ("chotlive-khoi-phuc-" + [guid]::NewGuid().ToString('N'))

function Invoke-Restore {
  $Node = Find-Node
  if (-not $Node) {
    if ($KiemTra) { Fail 'Can Node.js 22.13 tro len. Cai tu https://nodejs.org (ban LTS) roi chay lai.' }
    Say 'Cai Node.js (ban LTS) bang winget'
    Show (Invoke-Exe winget @('install', '--id', 'OpenJS.NodeJS.LTS', '-e', '--accept-source-agreements', '--accept-package-agreements'))
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
    $Node = Find-Node
    if (-not $Node) { Fail 'Chua cai duoc Node.js. Cai tay tu https://nodejs.org (ban LTS), mo lai PowerShell roi chay lai.' }
  }
  $NodeDir = Split-Path $Node
  $Npm = Join-Path $NodeDir 'npm.cmd'
  $env:Path = "$NodeDir;$env:Path"

  # Giai nen va kiem tra goi.
  if (-not (Test-Path $Goi)) { Fail "Khong thay file goi: $Goi" }
  New-Item -ItemType Directory -Force $T | Out-Null
  $null = Invoke-Exe tar.exe @('-xzf', $Goi, '-C', $T)
  if ($LASTEXITCODE -ne 0) { Fail "Khong giai nen duoc $Goi (file hong hoac chua tai xong?)." }
  $dirs = @(Get-ChildItem $T -Directory -Filter 'chotlive-goi-*')
  if ($dirs.Count -ne 1) { Fail "$Goi khong phai goi ChotLive." }
  $G = $dirs[0].FullName
  Say "Kiem tra goi $($dirs[0].Name)"
  foreach ($f in 'code\server.js', 'code\package.json', 'code\package-lock.json', 'data\susu.db', 'etc\chotlive.env', 'SHA256SUMS') {
    if (-not (Test-Path (Join-Path $G $f))) { Fail "Goi thieu $f." }
  }
  foreach ($line in [IO.File]::ReadAllLines((Join-Path $G 'SHA256SUMS'))) {
    if ($line -notmatch '^([0-9a-f]{64})\s+\*?\./(.+)$') { continue }
    $file = Join-Path $G ($Matches[2] -replace '/', '\')
    if (-not (Test-Path -LiteralPath $file)) { Fail "Goi thieu $($Matches[2])." }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLower() -ne $Matches[1]) { Fail "Goi bi sai lech so voi luc dong (ma kiem tra cua $($Matches[2]) khong khop)." }
  }
  [IO.File]::WriteAllText((Join-Path $T 'check.cjs'), $CheckJs, $Utf8)
  Show (Invoke-Exe $Node @('--no-warnings', (Join-Path $T 'check.cjs'), $G))
  if ($LASTEXITCODE -ne 0) { Fail 'Goi khong dung duoc (xem loi phia tren).' }
  $info = Join-Path $G 'THONG-TIN.txt'
  if (Test-Path $info) { Get-Content $info -Encoding UTF8 -TotalCount 4 | ForEach-Object { Write-Host "    $_" } }
  Say 'Goi dung duoc.'
  if ($CsdlMoi) {
    if (-not (Test-Path $CsdlMoi)) { Fail "Khong thay CSDL moi: $CsdlMoi" }
    [IO.File]::WriteAllText((Join-Path $T 'dbinfo.cjs'), $DbInfoJs, $Utf8)
    if ($ChapNhanItDon) { $env:CHAP_NHAN_IT_DON = '1' } else { Remove-Item Env:CHAP_NHAN_IT_DON -ErrorAction SilentlyContinue }
    Show (Invoke-Exe $Node @('--no-warnings', (Join-Path $T 'dbinfo.cjs'), (Join-Path $G 'data\susu.db'), $CsdlMoi))
    if ($LASTEXITCODE -ne 0) { Fail 'CSDL moi khong dung duoc.' }
  }
  if ($KiemTra) { return }

  # Dia chi web.
  $envLines = [IO.File]::ReadAllLines((Join-Path $G 'etc\chotlive.env')) | ForEach-Object { $_.TrimEnd("`r") }
  $OldAddress = ''
  $caddy = Join-Path $G 'etc\Caddyfile'
  if (Test-Path $caddy) {
    $m = Select-String -Path $caddy -Pattern '^([^#\s]\S*)\s*\{' | Select-Object -First 1
    if ($m) { $OldAddress = $m.Matches[0].Groups[1].Value }
  }
  if (-not $OldAddress) {
    $pu = $envLines | Where-Object { $_ -match '^PUBLIC_URL=https?://([^/]+)' } | Select-Object -First 1
    if ($pu -and $pu -match '^PUBLIC_URL=https?://([^/]+)') { $OldAddress = $Matches[1] }
  }
  $Ts = $null
  if ($DiaChi -eq 'tailscale') {
    $c = Get-Command tailscale -ErrorAction SilentlyContinue
    $Ts = if ($c) { $c.Source } elseif (Test-Path "$env:ProgramFiles\Tailscale\tailscale.exe") { "$env:ProgramFiles\Tailscale\tailscale.exe" } else { $null }
    if (-not $Ts) { Fail 'Chua co Tailscale. Cai app tu https://tailscale.com/download, dang nhap, roi chay lai.' }
    $dns = ''
    try { $dns = (((Invoke-Exe $Ts @('status', '--json') -DropStderr) -join "`n" | ConvertFrom-Json).Self.DNSName).TrimEnd('.') } catch {}
    if (-not $dns) { Fail 'Tailscale chua dang nhap hoac chua chay. Mo app Tailscale, dang nhap, roi chay lai.' }
    $PublicUrl = "https://$dns"
  } elseif ($DiaChi -match '^https://[A-Za-z0-9.-]+(:[0-9]+)?/?$') {
    $PublicUrl = $DiaChi.TrimEnd('/')
  } elseif ($DiaChi -eq 'noi-bo') {
    $PublicUrl = "http://localhost:$Port"
  } else {
    Fail 'Thieu hoac sai -DiaChi: dung tailscale, https://... hoac noi-bo.'
  }
  Say "Dia chi web: $PublicUrl"

  if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) {
    Fail "Cong $Port dang co chuong trinh khac dung (co the la mot server ChotLive dang chay). Tat no truoc, hoac dung -Port khac."
  }
  if ((Test-Path (Join-Path $ThuMuc 'data\susu.db')) -and -not $GhiDe) {
    Fail "May nay da co du lieu o $ThuMuc\data. Chac chan muon thay bang du lieu trong goi thi chay lai voi -GhiDe."
  }

  # Code.
  Say "Dat code vao $ThuMuc"
  $Moved = ''
  if (Test-Path $ThuMuc) { $Moved = "$ThuMuc.truoc-khoi-phuc-$Stamp"; Move-Item $ThuMuc $Moved }
  New-Item -ItemType Directory -Force $ThuMuc | Out-Null
  Copy-Item -Path (Join-Path $G 'code\*') -Destination $ThuMuc -Recurse -Force
  foreach ($s in 'dong-goi.sh', 'khoi-phuc.sh', 'khoi-phuc-mac.sh', 'khoi-phuc-windows.ps1') {
    $src = Join-Path $G $s
    if (Test-Path $src) { Copy-Item $src (Join-Path $ThuMuc "deploy\$s") -Force }
  }
  if (-not (Test-Path (Join-Path $ThuMuc 'deploy\khoi-phuc-windows.ps1'))) { Copy-Item $PSCommandPath (Join-Path $ThuMuc 'deploy\khoi-phuc-windows.ps1') -Force }
  Say 'Cai thu vien'
  Push-Location $ThuMuc
  try {
    $npmOut = Invoke-Exe $Npm @('ci', '--omit=dev', '--no-audit', '--no-fund')
    if ($LASTEXITCODE -ne 0) { Show ($npmOut | Select-Object -Last 15); Fail 'npm ci that bai.' }
  } finally { Pop-Location }

  # Cau hinh .env: giu nguyen khoa Viettel Post va mat khau cu, doi duong dan du lieu sang may nay.
  Say "Dat cau hinh $ThuMuc\.env"
  $dataSlash = (Join-Path $ThuMuc 'data') -replace '\\', '/'
  $drop = '^(PUBLIC_URL|BACKUP_RCLONE_PATH|PORT|HOST|DATA_DIR)='
  if ($ThuNghiem) { $drop = '^(PUBLIC_URL|BACKUP_RCLONE_PATH|PORT|HOST|DATA_DIR|TELEGRAM_BOT_TOKEN|TELEGRAM_ADMIN_CHAT_ID|BACKUP_PASSPHRASE|BACKUP_RCLONE_REMOTE|BACKUP_RCLONE_CONFIG)=' }
  $newEnv = New-Object System.Collections.Generic.List[string]
  foreach ($l in $envLines) {
    if ($l -match $drop) { continue }
    $newEnv.Add(($l -replace '/var/lib/chotlive', $dataSlash -replace '/opt/chotlive-data', $dataSlash))
  }
  $newEnv.Add("PUBLIC_URL=$PublicUrl")
  $newEnv.Add('HOST=127.0.0.1')
  if ($Port -ne 3000) { $newEnv.Add("PORT=$Port") }
  if (-not $ThuNghiem -and ($newEnv | Where-Object { $_ -match '^BACKUP_RCLONE_REMOTE=.' })) {
    $rc = Get-Command rclone -ErrorAction SilentlyContinue
    if (-not $rc) {
      Say 'Cai rclone (sao luu len Google Drive) bang winget'
      $null = Invoke-Exe winget @('install', '--id', 'Rclone.Rclone', '-e', '--accept-source-agreements', '--accept-package-agreements')
      $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
      $rc = Get-Command rclone -ErrorAction SilentlyContinue
    }
    if ($rc) { $newEnv.Add("BACKUP_RCLONE_PATH=$($rc.Source -replace '\\', '/')") }
    else { Write-Warning 'Chua cai duoc rclone: sao luu Google Drive se bao loi. Cai bang: winget install Rclone.Rclone' }
  }
  $EnvFile = Join-Path $ThuMuc '.env'
  [IO.File]::WriteAllText($EnvFile, (($newEnv -join "`n") + "`n"), $Utf8)
  Lock-Down $EnvFile
  if ($ThuNghiem) { Say 'THU NGHIEM: da bo bot Telegram va sao luu Google Drive khoi cau hinh may nay.' }

  # Du lieu.
  Say "Dat du lieu vao $ThuMuc\data"
  $Data = Join-Path $ThuMuc 'data'
  New-Item -ItemType Directory -Force $Data | Out-Null
  Copy-Item -Path (Join-Path $G 'data\*') -Destination $Data -Recurse -Force
  if ($CsdlMoi) {
    Copy-Item $CsdlMoi (Join-Path $Data 'susu.db') -Force
    Remove-Item (Join-Path $Data 'susu.db-wal'), (Join-Path $Data 'susu.db-shm') -Force -ErrorAction SilentlyContinue
    Say "Dung CSDL moi hon: $(Split-Path $CsdlMoi -Leaf)"
  }
  if ($ThuNghiem) {
    Remove-Item (Join-Path $Data 'vtp-connections.json'), (Join-Path $Data 'rclone.conf'), (Join-Path $Data 'vtp-secret.key') -Force -ErrorAction SilentlyContinue
    [IO.File]::WriteAllText((Join-Path $T 'lives-off.cjs'), $LivesOffJs, $Utf8)
    Show (Invoke-Exe $Node @('--no-warnings', (Join-Path $T 'lives-off.cjs'), (Join-Path $Data 'susu.db')))
    if ($LASTEXITCODE -ne 0) { Fail 'Khong tat duoc cac live trong ban thu.' }
    Say 'THU NGHIEM: da bo token Viettel Post va tat cac live dang theo doi trong ban du lieu cua may nay.'
  }
  Lock-Down $Data -Folder

  if (-not $GiuCheDoNgu) {
    Say 'Khong cho may tu ngu khi cam sac'
    $null = Invoke-Exe powercfg @('/change', 'standby-timeout-ac', '0')
    $null = Invoke-Exe powercfg @('/change', 'hibernate-timeout-ac', '0')
  }

  # Khoi dong.
  if ($KhongTuChay) {
    Say 'Chay server nen mot lan (khong cai tu chay)'
    $p = Start-Process -FilePath $Node -ArgumentList '--env-file=.env', '--no-warnings', 'server.js' -WorkingDirectory $ThuMuc `
      -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $Data 'server.log') -RedirectStandardError (Join-Path $Data 'server.err.log')
    Write-Host "    Ma tien trinh: $($p.Id). Tat: Stop-Process -Id $($p.Id)"
  } else {
    Say 'Cai tac vu tu chay khi dang nhap Windows va bat server'
    Show (Invoke-Exe powershell @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $ThuMuc 'scripts\cai-tu-chay-server.ps1')))
  }
  if (-not (Test-Healthy)) { Fail "Server chua len. Xem nhat ky trong $Data (server.log)." }

  if ($Ts) {
    Say 'Mo ra internet bang Tailscale Funnel'
    Show (Invoke-Exe $Ts @('funnel', '--bg', "$Port"))
    if ($LASTEXITCODE -ne 0) { Write-Warning "Tailscale Funnel chua bat duoc. Lam theo duong link Tailscale vua in ra de cho phep Funnel, roi chay: tailscale funnel --bg $Port" }
  }

  Write-Host ''
  Say "KHOI PHUC XONG: $PublicUrl"
  Write-Host "    Thu muc: $ThuMuc (code, data\, .env)."
  if ($Moved) { Write-Host "    Ban cu duoc doi sang $Moved (chua xoa)." }
  if (-not $KhongTuChay) {
    Write-Host '    Server tu chay khi DANG NHAP Windows: bat tu dang nhap (chay netplwiz, bo dau "Users must enter a user name and password").'
    Write-Host '    Trong BIOS bat "Restore on AC power loss" de may tu bat lai sau khi mat dien. Dat "Active hours" cho Windows Update.'
  }
  if ($ThuNghiem) {
    Write-Host '    Day la ban THU NGHIEM: khong co token Viettel Post, Telegram, sao luu Drive, khong noi lai live.'
  } elseif ($OldAddress -and ($PublicUrl -replace '^https?://', '') -ne $OldAddress) {
    Write-Host ''
    Write-Host "    Dia chi da doi: $OldAddress -> $($PublicUrl -replace '^https?://', ''). Con phai lam:"
    Write-Host '    1. Moi shop dung Viettel Post: dan dia chi webhook moi (mo muc Viettel Post trong app de xem) vao partner2.viettelpost.vn.'
    Write-Host "    2. Build lai app iOS va Android voi dia chi $PublicUrl roi cai lai."
    Write-Host '    3. Tat han va xoa may chu cu (khong bao gio de hai server cung chay).'
  }
}

$code = 0
try { Invoke-Restore }
catch { Write-Host "LOI: $($_.Exception.Message)" -ForegroundColor Red; $code = 1 }
finally { if (Test-Path $T) { Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue } }
exit $code
