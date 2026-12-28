# Gỡ Tab Media Menu: tắt script, xóa lối tắt khởi động, mục trong Settings > Apps và các file đã cài.
# Không gỡ AutoHotkey (script khác có thể đang dùng). Extension phải tự bấm Remove trong Chrome.
#   -Quiet: không hỏi, không mở Chrome
param([switch]$Quiet)

$ErrorActionPreference = 'Stop'
$key   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TabMediaMenu'
$dest  = (Get-ItemProperty $key -ErrorAction SilentlyContinue).InstallLocation   # chỗ đã chọn lúc cài
if (-not $dest) { $dest = Join-Path $env:USERPROFILE 'Tools\TabMediaMenu' }
$title = 'Tab Media Menu'
Add-Type -AssemblyName System.Windows.Forms

function Show-Box($text, $buttons, $icon) {
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
    try { [System.Windows.Forms.MessageBox]::Show($owner, $text, $title, $buttons, $icon) } finally { $owner.Dispose() }
}

try {
    if (-not $Quiet) {
        $answer = Show-Box "Gỡ Tab Media Menu khỏi máy này?`n`nCác phím tắt của nó sẽ ngừng hoạt động." 'YesNo' 'Question'
        if ($answer -ne 'Yes') { exit }
    }

    Set-Location $env:TEMP
    Get-CimInstance Win32_Process -Filter "Name LIKE 'AutoHotkey%'" |
        Where-Object { $_.CommandLine -like '*SoundShortcut.ahk*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    # Bỏ đăng ký trước khi tắt, để extension không bật lại chương trình phụ
    $hostKey = 'HKCU:\Software\Google\Chrome\NativeMessagingHosts\com.tabmediamenu.audio'
    if (Test-Path $hostKey) { Remove-Item $hostKey -Recurse -Force }
    $running = @(Get-Process TabMediaHost -ErrorAction SilentlyContinue)
    if ($running) { $running | Stop-Process -Force; $running | Wait-Process -Timeout 5 -ErrorAction SilentlyContinue }

    $lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'SoundShortcut.lnk'
    if (Test-Path $lnk) { Remove-Item $lnk -Force }

    # Chỉ xóa những gì trình cài đã chép; thư mục chỉ bị xóa khi không còn gì khác bên trong
    foreach ($name in 'extension', 'SoundShortcut.ahk', 'hotkeys.ini', 'app.ico', 'app-off.ico', 'TabMediaMenu.lnk',
                      'TabMediaHost.exe', 'audio-host.json', 'uninstall.ps1', 'update.ps1') {
        $path = Join-Path $dest $name
        if (Test-Path $path) { Remove-Item $path -Recurse -Force }
    }
    if ((Test-Path $dest) -and -not (Get-ChildItem $dest -Force)) { Remove-Item $dest -Force }

    if (Test-Path $key) { Remove-Item $key -Recurse -Force }

    if (-not $Quiet) {
        $chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
                    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
                    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") |
            Where-Object { Test-Path $_ } | Select-Object -First 1
        if ($chrome) { Start-Process $chrome 'chrome://extensions' }
        Show-Box "Đã gỡ xong.`n`nCòn một bước trong Chrome: ở trang chrome://extensions, bấm Remove trên thẻ Tab Media Menu." 'OK' 'Information' | Out-Null
    }
} catch {
    if ($Quiet) { throw }
    Show-Box "Gỡ chưa xong: $($_.Exception.Message)" 'OK' 'Error' | Out-Null
    exit 1
}
