# Cập nhật Tab Media Menu: so phiên bản với GitHub, hỏi người dùng, tải tab-media-menu.zip rồi chạy trình cài trong đó.
# SoundShortcut.ahk gọi khi bấm "Kiểm tra cập nhật…". File này nằm trong thư mục cài.
#   -Startup yes|no: giữ nguyên lựa chọn khởi động cùng Windows;  -Quiet: không hỏi, không hiện hộp thoại, lỗi thì báo ra ngoài
param(
    [ValidateSet('yes', 'no')][string]$Startup = 'yes',
    [string]$Source = 'https://raw.githubusercontent.com/HieuBigby/tab-media-menu/main',
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # thanh tiến độ làm Invoke-WebRequest tải rất chậm
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$dest = $PSScriptRoot
Add-Type -AssemblyName System.Windows.Forms

function Show-Box($text, $buttons, $icon) {
    if ($Quiet) { Write-Output $text; return }
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
    try { [System.Windows.Forms.MessageBox]::Show($owner, $text, 'Tab Media Menu', $buttons, $icon) } finally { $owner.Dispose() }
}

function Get-FileVersion($path) {
    [version](Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json).version
}

# Bấm hai lần liền thì chỉ chạy một
$mutex = New-Object Threading.Mutex($false, 'Local\TabMediaMenu.Update')
try { $free = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $free = $true }
if (-not $free) { exit }

$temp = Join-Path $env:TEMP ('TabMediaMenu-' + [guid]::NewGuid().ToString('N'))
try {
    $installed = Get-FileVersion (Join-Path $dest 'extension\manifest.json')
    try {
        $latest = [version]((Invoke-WebRequest "$Source/package/extension/manifest.json" -UseBasicParsing -TimeoutSec 15).Content | ConvertFrom-Json).version
    } catch { throw "Không xem được phiên bản mới trên GitHub. Kiểm tra mạng rồi thử lại.`n`n$($_.Exception.Message)" }

    if ($latest -le $installed) {
        Show-Box "Bạn đang dùng bản mới nhất ($installed)." 'OK' 'Information' | Out-Null
        exit
    }
    if (-not $Quiet) {
        $answer = Show-Box "Có bản mới: $latest (đang dùng $installed).`n`nCập nhật bây giờ? Phím tắt tạm ngừng khoảng nửa phút trong lúc cài." 'YesNo' 'Question'
        if ($answer -ne 'Yes') { exit }
    }

    New-Item -ItemType Directory $temp | Out-Null
    $zip = Join-Path $temp 'tab-media-menu.zip'
    $new = Join-Path $temp 'package'
    Invoke-WebRequest "$Source/tab-media-menu.zip" -UseBasicParsing -TimeoutSec 120 -OutFile $zip
    Expand-Archive -LiteralPath $zip -DestinationPath $new
    # GitHub giữ bản cũ của file trong vài phút, nên file zip có thể chưa kịp mới theo
    if ((Get-FileVersion (Join-Path $new 'extension\manifest.json')) -ne $latest) {
        throw 'Bản mới vừa được đưa lên, GitHub chưa cập nhật xong. Thử lại sau vài phút.'
    }

    # Trình cài tắt app, chép file, bật lại app. Chỗ cài và hotkeys.ini giữ nguyên.
    $log = Join-Path $temp 'install.log'
    $installArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$new\install.ps1`" -Dest `"$dest`" -Startup $Startup -NoChrome"
    $process = Start-Process powershell.exe $installArgs -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $null = $process.Handle   # thiếu dòng này thì ExitCode bị trống
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
        throw "Trình cài báo lỗi:`n$((Get-Content -LiteralPath "$log.err" -TotalCount 5) -join "`n")"
    }
    Show-Box "Đã cập nhật lên $latest.`n`nExtension trong Chrome tự tải lại trong khoảng một phút." 'OK' 'Information'
} catch {
    if ($Quiet) { throw }
    Show-Box "Chưa cập nhật được.`n`n$($_.Exception.Message)" 'OK' 'Error' | Out-Null
    exit 1
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
    $mutex.ReleaseMutex()
}
