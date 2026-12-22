<#
  XAMPP MariaDB repair for "MySQL won't start" (damaged system tables). Your databases are not touched.

  1. Stops mysqld if it is running.
  2. Copies mysql\data -> mysql\data_old_<timestamp>     (full backup, nothing is deleted)
  3. Replaces only the Aria system tables (mysql\*.MAI/.MAD/.frm) and aria_log* from mysql\backup.
     ibdata1, ib_logfile* and every database folder stay as they are, so they keep matching.
  4. Adds "console" to my.ini if it is missing. Without it, MariaDB 10.4 started hidden (XAMPP panel)
     writes its log into the system tables, which is what damages them.
  5. Starts mysqld and checks it stays up.

  Usage (from PowerShell):
    powershell -ExecutionPolicy Bypass -File C:\xampp\mysql-fix\fix-mysql.ps1
    ... -NoStart               # repair the files but don't start the server
  Or double-click fix-mysql.bat.

  Never copy ib_logfile* or ibdata1 from mysql\backup over a used data folder: that causes
  "log sequence number is in the future". If you already see that error, run rebuild-mysql.bat.
#>
param(
    [string]$Xampp = 'C:\xampp',
    [switch]$NoStart,
    [int]$WatchSeconds = 30
)

$ErrorActionPreference = 'Stop'
$mysql   = Join-Path $Xampp 'mysql'
$data    = Join-Path $mysql 'data'
$backup  = Join-Path $mysql 'backup'
$bin     = Join-Path $mysql 'bin'
$stamp   = Get-Date -Format 'yyyyMMdd_HHmmss'
$old     = Join-Path $mysql "data_old_$stamp"
$logFile = Join-Path $PSScriptRoot "fix-mysql_$stamp.log"
$ini     = Join-Path $bin 'my.ini'

function Write-Step($msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg
    Write-Host $line
    Add-Content -Path $logFile -Value $line
}

# Only the mysqld that belongs to this XAMPP folder (Path is empty when we may not read it).
function Get-Mysqld {
    Get-Process mysqld -ErrorAction SilentlyContinue |
        Where-Object { -not $_.Path -or $_.Path -ieq (Join-Path $bin 'mysqld.exe') }
}

function Test-MysqlUp {
    # PowerShell 5.1 turns a native program's stderr into a fatal error under 'Stop'.
    $ErrorActionPreference = 'Continue'
    & (Join-Path $bin 'mysqladmin.exe') "--defaults-file=$ini" -u root --connect-timeout=3 ping 2>$null | Out-Null
    return ($LASTEXITCODE -eq 0)
}

# --- checks -------------------------------------------------------------------
if (-not (Test-Path $data))   { throw "Data folder not found: $data" }
if (-not (Test-Path $backup)) { throw "Backup folder not found: $backup (XAMPP's clean copy)" }

$needBytes = (Get-ChildItem $data -Recurse -File | Measure-Object Length -Sum).Sum
$drive = Get-PSDrive -Name ($mysql.Substring(0, 1))
if ($drive.Free -lt ($needBytes * 1.1)) {
    throw ("Not enough disk space: need about {0:N0} MB, free {1:N0} MB" -f ($needBytes / 1MB), ($drive.Free / 1MB))
}

# --- 1. stop ------------------------------------------------------------------
$proc = Get-Mysqld
if ($proc) {
    Write-Step "Stopping mysqld (pid $($proc.Id -join ','))"
    $ErrorActionPreference = 'Continue'   # see Test-MysqlUp
    & (Join-Path $bin 'mysqladmin.exe') "--defaults-file=$ini" -u root --connect-timeout=3 shutdown 2>$null | Out-Null
    $stopping = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = 'Stop'
    if ($stopping) {
        # A clean shutdown writes the buffer pool to disk first; give it time instead of killing it.
        for ($i = 0; $i -lt 60 -and (Get-Mysqld); $i++) { Start-Sleep -Seconds 1 }
    }
    Get-Mysqld | Stop-Process -Force
    Start-Sleep -Seconds 2
}
if (Get-Mysqld) { throw "mysqld is still running; stop it in the XAMPP panel and retry." }

# --- 2. backup (copy) ---------------------------------------------------------
Write-Step "Backing up: $data -> $old"
Copy-Item -Path $data -Destination $old -Recurse

# --- 3. replace only the Aria system tables -----------------------------------
$sysData   = Join-Path $data 'mysql'
$sysBackup = Join-Path $backup 'mysql'
$tables = @(Get-ChildItem $sysBackup -Filter '*.MAI' -File | ForEach-Object { $_.BaseName })
if (-not $tables) { throw "No Aria system tables found in $sysBackup (nothing has been changed)" }
try {
    Write-Step "Replacing $($tables.Count) system tables from $sysBackup"
    foreach ($t in $tables) {
        foreach ($ext in 'frm', 'MAI', 'MAD') {
            Copy-Item -Path (Join-Path $sysBackup "$t.$ext") -Destination (Join-Path $sysData "$t.$ext") -Force
        }
    }
    Write-Step "Replacing the Aria log files"
    Get-ChildItem $data -Filter 'aria_log*' -File | Remove-Item -Force
    Copy-Item -Path (Join-Path $backup 'aria_log*') -Destination $data -Force
}
catch {
    Write-Step "FAILED: $($_.Exception.Message) - your full backup is $old"
    throw
}

# --- 4. my.ini: console -------------------------------------------------------
$iniText = [IO.File]::ReadAllText($ini)
if ($iniText -notmatch '(?m)^\s*console\s*\r?$') {
    Write-Step "Adding 'console' to $ini (backup: my.ini.bak_$stamp)"
    Copy-Item $ini "$ini.bak_$stamp"
    $iniText = ([regex]'(?m)^\[mysqld\][ \t]*\r?$').Replace($iniText, "[mysqld]`r`nconsole`r", 1)
    [IO.File]::WriteAllText($ini, $iniText, (New-Object Text.UTF8Encoding $false))
}

if ($NoStart) { Write-Step "Done (not started). Backup: $old"; exit 0 }

# --- 5. start + watch ---------------------------------------------------------
Write-Step "Starting mysqld"
# --console sends the server log to our own file, so a crash right after start is not lost.
$serverLog = Join-Path $PSScriptRoot "mysqld_$stamp.log"
Start-Process -FilePath (Join-Path $bin 'mysqld.exe') `
    -ArgumentList "--defaults-file=`"$(Join-Path $bin 'my.ini')`"", '--standalone', '--console' `
    -RedirectStandardError $serverLog -RedirectStandardOutput "$serverLog.out" -WindowStyle Hidden

$up = $false
for ($i = 0; $i -lt 60 -and -not $up; $i++) { Start-Sleep -Seconds 1; $up = Test-MysqlUp }
if (-not $up) { Write-Step "mysqld did not answer. See $serverLog. Backup: $old"; exit 1 }

Write-Step "mysqld is up - watching for $WatchSeconds s"
Start-Sleep -Seconds $WatchSeconds
if (-not (Test-MysqlUp)) { Write-Step "mysqld died after starting. See $serverLog. Backup: $old"; exit 1 }

Write-Step "OK - MySQL is running. Backup kept at $old (delete it once you're happy)."
Write-Step "Note: user accounts/passwords were reset to XAMPP defaults (root, no password)."
