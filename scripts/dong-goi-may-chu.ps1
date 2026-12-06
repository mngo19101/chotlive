# Dong goi TOAN BO ChotLive dang chay tren may chu (code, du lieu, cau hinh, khoa) thanh mot file va tai ve laptop.
# Co file nay va mot may Ubuntu moi la dung lai duoc y nhu cu. Xem docs\chuyen-may-chu.md.
#   Cat du phong (server van chay) : powershell -ExecutionPolicy Bypass -File scripts\dong-goi-may-chu.ps1
#   Chuyen may that (tat server cu): powershell -ExecutionPolicy Bypass -File scripts\dong-goi-may-chu.ps1 -StopServer
#   Tu dong moi Chu nhat 10 gio    : powershell -ExecutionPolicy Bypass -File scripts\dong-goi-may-chu.ps1 -Install
#   Go tu dong                     : powershell -ExecutionPolicy Bypass -File scripts\dong-goi-may-chu.ps1 -Uninstall
# Goi nam o data\goi-chuyen-may (thu muc data khong len git). Goi CHUA BI MAT: khong dua len cho cong khai.
param(
  [string]$Server = '',
  [string]$User = 'ubuntu',
  [string]$Key = (Join-Path $env:USERPROFILE '.ssh\chotlive-aws.pem'),
  [int]$Keep = 4,
  [switch]$StopServer,
  [switch]$Install,
  [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'

$TaskName = 'ChotLive Dong Goi May Chu'
$ProjectDir = Split-Path -Parent $PSScriptRoot
$Dest = Join-Path $ProjectDir 'data\goi-chuyen-may'
$Log = Join-Path $Dest 'nhat-ky.txt'

if ($Uninstall) {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  Write-Host "Da go tac vu '$TaskName'. Cac goi da tai van con trong $Dest."
  exit 0
}

if ($Install) {
  $Action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`"" -WorkingDirectory $ProjectDir
  $Trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At '10:00'
  $Principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
  $Settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
    -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
  Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Settings $Settings -Principal $Principal -Force | Out-Null
  Write-Host "Da cai tac vu '$TaskName': moi Chu nhat 10 gio sang dong goi may chu ve $Dest (giu $Keep goi)."
  exit 0
}

New-Item -ItemType Directory -Force $Dest | Out-Null
function Note($text) {
  $line = "{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $text
  Add-Content -Path $Log -Value $line -Encoding utf8
  Write-Host $text
}

$Stage = Join-Path $env:TEMP ("chotlive-dong-goi-" + [guid]::NewGuid().ToString('N'))
try {
  if (-not $Server) {
    $HostFile = Join-Path $ProjectDir 'data\aws-host.txt'
    if (-not (Test-Path $HostFile)) { throw "Chua co $HostFile. Ghi dia chi may chu vao do hoac dung -Server." }
    $Server = (Get-Content $HostFile -TotalCount 1).Trim()
  }
  if (-not (Test-Path $Key)) { throw "Khong thay khoa SSH: $Key" }
  $Target = "$User@$Server"
  $Ssh = @('-i', $Key, '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=20', '-o', 'StrictHostKeyChecking=accept-new')
  $Remote = '/tmp/chotlive-dong-goi'

  # Script chay tren Linux phai co xuong dong kieu Linux.
  New-Item -ItemType Directory -Force $Stage | Out-Null
  $files = @{
    'dong-goi.sh'      = 'deploy\dong-goi.sh'
    'khoi-phuc.sh'     = 'deploy\khoi-phuc.sh'
    'khoi-phuc-mac.sh' = 'deploy\khoi-phuc-mac.sh'
    'khoi-phuc-windows.ps1' = 'deploy\khoi-phuc-windows.ps1'
    'DOC-TOI-TRUOC.md' = 'docs\chuyen-may-chu.md'
  }
  foreach ($name in $files.Keys) {
    $text = [IO.File]::ReadAllText((Join-Path $ProjectDir $files[$name])) -replace "`r`n", "`n"
    [IO.File]::WriteAllText((Join-Path $Stage $name), $text, (New-Object Text.UTF8Encoding($false)))
  }

  & ssh @Ssh $Target "rm -rf $Remote && mkdir -m 700 $Remote" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Khong vao duoc may chu $Server." }
  foreach ($name in $files.Keys) {
    & scp @Ssh (Join-Path $Stage $name) "${Target}:$Remote/$name" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Khong chep duoc $name len may chu." }
  }

  if ($StopServer) {
    Note 'Tat han server cu roi moi dong goi (-StopServer).'
    $out = & ssh @Ssh $Target "sudo DUNG_SERVER=1 bash $Remote/dong-goi.sh $Remote"
  } else {
    $out = & ssh @Ssh $Target "sudo bash $Remote/dong-goi.sh $Remote"
  }
  $ok = $LASTEXITCODE -eq 0
  $out | Select-Object -SkipLast 1 | ForEach-Object { Write-Host $_ }
  if (-not $ok) { throw 'Dong goi tren may chu that bai (xem loi phia tren).' }
  $RemoteFile = ("$($out | Select-Object -Last 1)").Trim()
  if ($RemoteFile -notmatch '^/tmp/chotlive-dong-goi/chotlive-goi-\d{8}-\d{6}\.tar\.gz$') { throw "Ket qua la: $RemoteFile" }
  $Name = Split-Path $RemoteFile -Leaf
  $Local = Join-Path $Dest $Name

  & scp @Ssh "${Target}:$RemoteFile" "$Local.tmp" | Out-Null
  $copied = $LASTEXITCODE
  & ssh @Ssh $Target "rm -rf $Remote" | Out-Null
  if ($copied -ne 0) { throw 'Tai goi ve khong thanh cong.' }
  $bytes = [IO.File]::ReadAllBytes("$Local.tmp")
  if ($bytes.Length -lt 1024 -or $bytes[0] -ne 0x1f -or $bytes[1] -ne 0x8b) { Remove-Item "$Local.tmp" -Force; throw 'File tai ve khong phai goi hop le.' }
  Move-Item "$Local.tmp" $Local -Force
  Note ("Da tai {0} ({1:N1} MB)." -f $Name, ($bytes.Length / 1MB))
  if ($StopServer) { Note "Server tren $Server dang TAT. Buoc tiep theo: docs\chuyen-may-chu.md muc 3." }

  Get-ChildItem $Dest -Filter 'chotlive-goi-*.tar.gz' | Sort-Object Name -Descending | Select-Object -Skip $Keep | Remove-Item -Force
} catch {
  Note "LOI: $($_.Exception.Message)"
  exit 1
} finally {
  if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
}
