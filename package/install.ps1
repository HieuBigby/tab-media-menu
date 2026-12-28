# Cài "Điều khiển nhạc Chrome bằng phím tắt" trên một máy Windows.
#   1. Cài AutoHotkey v2 nếu chưa có (qua winget)
#   2. Hỏi chỗ cài (mặc định %USERPROFILE%\Tools\TabMediaMenu, hoặc chỗ đang cài), rồi chép extension + script vào đó
#   3. Hỏi có khởi động cùng Windows không, thêm mục gỡ vào Settings > Apps, rồi bật luôn
#   4. Biên dịch chương trình phụ (âm thanh của ứng dụng khác) và cho Chrome biết chỗ của nó
#   5. Mở chrome://extensions và chép sẵn đường dẫn extension vào clipboard
# Chạy:  nháy đúp Setup.cmd
#   -Dest <thư mục>: cài vào đúng thư mục này;  -Startup yes|no: khỏi hỏi (cả chỗ cài);  -NoChrome: không mở Chrome (khi chỉ cập nhật)
param(
    [ValidateSet('ask', 'yes', 'no')][string]$Startup = 'ask',
    [string]$Dest,
    [switch]$NoChrome
)

$ErrorActionPreference = 'Stop'
$src  = $PSScriptRoot
$key  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TabMediaMenu'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

// Font bitmap cũ của cửa sổ lệnh không có đủ chữ tiếng Việt (ể, ở, ự… thành dấu ?), nên đổi sang Consolas.
public static class TmmConsole {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct FontInfo {
        public uint Size, Index; public short Width, Height; public uint Family, Weight;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Face;
    }
    [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int n);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool GetCurrentConsoleFontEx(IntPtr h, bool max, ref FontInfo f);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool SetCurrentConsoleFontEx(IntPtr h, bool max, ref FontInfo f);
    public static void UseVietnameseFont() {
        IntPtr h = GetStdHandle(-11);
        FontInfo f = new FontInfo(); f.Size = (uint)Marshal.SizeOf(typeof(FontInfo));
        if (!GetCurrentConsoleFontEx(h, false, ref f)) return;
        if (f.Face == "Consolas" || (f.Face ?? "").StartsWith("Cascadia")) return;
        f.Index = 0; f.Width = 0; f.Height = Math.Max(f.Height, (short)18); f.Family = 54; f.Weight = 400; f.Face = "Consolas";
        SetCurrentConsoleFontEx(h, false, ref f);
    }
}

// WScript.Shell làm hỏng đường dẫn có chữ tiếng Việt, nên tạo lối tắt bằng IShellLinkW.
[ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ITmmLink {
    void GetPath(); void GetIDList(); void SetIDList(); void GetDescription(); void SetDescription(); void GetWorkingDirectory();
    void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string s);
    void GetArguments();
    void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string s);
    void GetHotkey(); void SetHotkey(); void GetShowCmd(); void SetShowCmd(); void GetIconLocation();
    void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string s, int i);
    void SetRelativePath(); void Resolve();
    void SetPath([MarshalAs(UnmanagedType.LPWStr)] string s);
}
[ComImport, Guid("00021401-0000-0000-C000-000000000046")] class TmmLinkObject { }
public static class TmmShortcut {
    public static void Save(string file, string target, string args, string dir, string icon) {
        ITmmLink l = (ITmmLink)new TmmLinkObject();
        l.SetPath(target); l.SetArguments(args); l.SetWorkingDirectory(dir); l.SetIconLocation(icon, 0);
        ((IPersistFile)l).Save(file, true);
    }
}
'@
try { [TmmConsole]::UseVietnameseFont() } catch { }

function Step($text) { Write-Host "`n==> $text" -ForegroundColor Cyan }

function Find-Ahk {
    @("$env:ProgramFiles\AutoHotkey\v2\AutoHotkey64.exe",
      "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe") |
        Where-Object { Test-Path $_ } | Select-Object -First 1
}

# Chỗ đang cài: theo Settings > Apps, không có thì xem chỗ mặc định
function Find-Installed {
    $default = Join-Path $env:USERPROFILE 'Tools\TabMediaMenu'
    $saved = (Get-ItemProperty $key -ErrorAction SilentlyContinue).InstallLocation
    @($saved, $default) | Where-Object { $_ -and (Test-Path -LiteralPath (Join-Path $_ 'SoundShortcut.ahk')) } | Select-Object -First 1
}

# Trả về lý do không cài được vào thư mục này, hoặc $null nếu được
function Test-Dest($path) {
    if ($path -match '[\[\]]') { return 'Đường dẫn không được có dấu [ hoặc ].' }
    if ($path.TrimEnd('\') -eq $src.TrimEnd('\')) { return 'Đây là thư mục chứa trình cài, hãy chọn chỗ khác.' }
    try {
        New-Item -ItemType Directory -Force $path | Out-Null
        $probe = Join-Path $path ('thu-' + [guid]::NewGuid().ToString('N'))
        [IO.File]::WriteAllText($probe, '')
        [IO.File]::Delete($probe)
    } catch { return 'Không ghi được vào thư mục này (có thể cần quyền admin).' }
}

function Select-Folder {
    Add-Type -AssemblyName System.Windows.Forms
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog -Property @{
        Description = 'Chọn nơi cài. Trình cài tạo thư mục TabMediaMenu trong đó.'
    }
    try {
        if ($dialog.ShowDialog($owner) -ne 'OK') { return }
        if ((Split-Path $dialog.SelectedPath -Leaf) -eq 'TabMediaMenu') { return $dialog.SelectedPath }
        return Join-Path $dialog.SelectedPath 'TabMediaMenu'
    } finally { $dialog.Dispose(); $owner.Dispose() }
}

# 1. AutoHotkey v2
Step 'Kiểm tra AutoHotkey v2'
$ahk = Find-Ahk
if (-not $ahk) {
    Write-Host 'Chưa có, đang cài qua winget...'
    winget install --id AutoHotkey.AutoHotkey -e --accept-source-agreements --accept-package-agreements
    $ahk = Find-Ahk
    if (-not $ahk) { throw 'Không tìm thấy AutoHotkey v2 sau khi cài. Cài tay từ autohotkey.com rồi chạy lại.' }
}
Write-Host "OK: $ahk"

# 2. Chỗ cài. Hỏi xong mới tắt bản đang chạy và chép file.
$old = Find-Installed
if ($Dest) {
    $Dest = [IO.Path]::GetFullPath($Dest).TrimEnd('\')
    $Dest = $Dest.Substring(0, 1).ToUpper() + $Dest.Substring(1)   # Chrome tính ID extension theo chữ ổ đĩa viết hoa
    $problem = Test-Dest $Dest
    if ($problem) { throw "$problem ($Dest)" }
} else {
    $Dest = if ($old) { $old } else { Join-Path $env:USERPROFILE 'Tools\TabMediaMenu' }
    if ($Startup -eq 'ask') {
        Step 'Chỗ cài'
        while ($true) {
            Write-Host $(if ($Dest -eq $old) { "Đang cài ở: $Dest" } else { "Sẽ cài vào: $Dest" })
            $reply = Read-Host 'Nhấn Enter để cài vào đây, hoặc gõ C rồi Enter để chọn chỗ khác'
            if ($reply -match '^\s*c') {
                $picked = Select-Folder
                if ($picked) { $Dest = $picked }
                continue
            }
            $problem = Test-Dest $Dest
            if (-not $problem) { break }
            Write-Host $problem -ForegroundColor Yellow
        }
    }
}
$moved = $old -and $old.TrimEnd('\') -ne $Dest

# Chép file (tắt bản đang chạy trước để không bị khóa file)
Step "Chép file vào $dest"
Get-CimInstance Win32_Process -Filter "Name LIKE 'AutoHotkey%'" |
    Where-Object { $_.CommandLine -like '*SoundShortcut.ahk*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Get-Process TabMediaHost -ErrorAction SilentlyContinue | Stop-Process -Force
New-Item -ItemType Directory -Force $dest | Out-Null
Copy-Item (Join-Path $src 'extension') $dest -Recurse -Force
foreach ($name in 'SoundShortcut.ahk', 'app.ico', 'app-off.ico', 'uninstall.ps1', 'update.ps1') {
    Copy-Item (Join-Path $src $name) $dest -Force
}
# Đổi chỗ cài thì mang theo phím tắt người dùng đã đổi
if ($moved -and (Test-Path -LiteralPath (Join-Path $old 'hotkeys.ini'))) {
    Copy-Item -LiteralPath (Join-Path $old 'hotkeys.ini') $dest -Force
}
Get-ChildItem $dest -Recurse -File | Unblock-File
$script = Join-Path $dest 'SoundShortcut.ahk'
$extDir = Join-Path $dest 'extension'
Write-Host 'OK'

# 3. Khởi động cùng Windows (đổi lại được trong menu của icon ở khay hệ thống)
Step 'Khởi động cùng Windows'
if ($Startup -eq 'ask') {
    $reply = Read-Host 'Tự bật mỗi khi mở máy? [Y/n]'
    $Startup = if ($reply -match '^\s*[nk]') { 'no' } else { 'yes' }
}
$lnkPath = Join-Path ([Environment]::GetFolderPath('Startup')) 'SoundShortcut.lnk'
if ($Startup -eq 'yes') {
    [TmmShortcut]::Save($lnkPath, $ahk, "`"$script`"", $dest, (Join-Path $dest 'app.ico'))
    # Bỏ trạng thái "Disabled" nếu trước đó bị tắt trong Task Manager
    $approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
    Remove-ItemProperty $approved -Name 'SoundShortcut.lnk' -ErrorAction SilentlyContinue
    Write-Host 'OK: có'
} else {
    if (Test-Path $lnkPath) { Remove-Item $lnkPath -Force }
    Write-Host 'OK: không'
}

# Mục trong Settings > Apps
New-Item $key -Force | Out-Null
$version = (Get-Content (Join-Path $extDir 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json).version
@{
    DisplayName     = 'Tab Media Menu'
    DisplayVersion  = $version
    DisplayIcon     = Join-Path $dest 'app.ico'
    InstallLocation = $dest
    UninstallString = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $dest 'uninstall.ps1')`""
}.GetEnumerator() | ForEach-Object { Set-ItemProperty $key -Name $_.Key -Value $_.Value }
Set-ItemProperty $key -Name NoModify -Value 1 -Type DWord
Set-ItemProperty $key -Name NoRepair -Value 1 -Type DWord

# Bật qua Windows Explorer (như tự nháy đúp), không bật thẳng từ đây: nếu trình cài được chạy từ một app khác
# (ví dụ Claude), Windows coi script là một phần của app đó và tắt theo mỗi khi app đó cập nhật.
$appLnkPath = Join-Path $dest 'TabMediaMenu.lnk'
[TmmShortcut]::Save($appLnkPath, $ahk, "`"$script`"", $dest, (Join-Path $dest 'app.ico'))
explorer.exe "$appLnkPath"
$running = $null
for ($i = 0; $i -lt 20 -and -not $running; $i++) {
    Start-Sleep -Milliseconds 500
    $running = Get-CimInstance Win32_Process -Filter "Name LIKE 'AutoHotkey%'" |
        Where-Object { $_.CommandLine -like "*$script*" }
}
if (-not $running) { throw "Chưa bật được app. Nháy đúp file này để bật: $appLnkPath" }
Write-Host 'Đang chạy: Win+Alt+W / S / Q. Icon nốt nhạc ở khay hệ thống: chuột phải để bật/tắt, đổi phím tắt, gỡ.'

# 4. Chương trình phụ. Lỗi ở đây thì menu vẫn dùng được, chỉ thiếu phần "Ứng dụng khác".
Step 'Biên dịch chương trình phụ (âm thanh của ứng dụng khác)'
try {
    $hostExe = Join-Path $dest 'TabMediaHost.exe'
    # Biên dịch ra file tạm rồi mới thay: extension đang chạy có thể vừa bật lại bản cũ, làm file bị khóa
    $newExe = Join-Path $dest 'TabMediaHost.new.exe'
    & (Join-Path $src 'audio-host\build.ps1') -Out $newExe
    for ($i = 1; ; $i++) {
        try {
            Get-Process TabMediaHost -ErrorAction SilentlyContinue | Stop-Process -Force
            Move-Item -LiteralPath $newExe $hostExe -Force
            break
        } catch { if ($i -ge 10) { throw }; Start-Sleep -Milliseconds 300 }
    }

    # Chrome chỉ cho đúng extension này gọi. ID của extension nạp từ thư mục = SHA-256 của đường dẫn, đổi 0-f thành a-p.
    $hash = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::Unicode.GetBytes($extDir))[0..15]
    $extId = -join ($hash | ForEach-Object { [char](97 + ($_ -shr 4)); [char](97 + ($_ -band 15)) })
    $hostJson = Join-Path $dest 'audio-host.json'
    $manifest = [ordered]@{
        name            = 'com.tabmediamenu.audio'
        description     = 'Tab Media Menu: audio of other apps'
        path            = $hostExe
        type            = 'stdio'
        allowed_origins = @("chrome-extension://$extId/")
    } | ConvertTo-Json
    [IO.File]::WriteAllText($hostJson, $manifest)   # UTF-8 không BOM
    $hostKey = 'HKCU:\Software\Google\Chrome\NativeMessagingHosts\com.tabmediamenu.audio'
    New-Item $hostKey -Force | Out-Null
    Set-Item $hostKey -Value $hostJson
    Write-Host 'OK'
} catch {
    Write-Warning "Bỏ qua phần 'Ứng dụng khác': $($_.Exception.Message)"
}

# Đổi chỗ cài: dọn bản ở chỗ cũ (chỉ những file trình cài đã chép)
if ($moved) {
    Step "Dọn bản cũ ở $old"
    try {
        $running = @(Get-Process TabMediaHost -ErrorAction SilentlyContinue)
        if ($running) { $running | Stop-Process -Force; $running | Wait-Process -Timeout 5 -ErrorAction SilentlyContinue }
        foreach ($name in 'extension', 'SoundShortcut.ahk', 'hotkeys.ini', 'app.ico', 'app-off.ico', 'TabMediaMenu.lnk',
                          'TabMediaHost.exe', 'audio-host.json', 'uninstall.ps1', 'update.ps1') {
            $path = Join-Path $old $name
            if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
        }
        if (-not (Get-ChildItem -LiteralPath $old -Force)) { Remove-Item -LiteralPath $old -Force }
        Write-Host 'OK'
    } catch { Write-Warning "Chưa dọn hết: $($_.Exception.Message)" }
    Write-Host 'Trong Chrome, bấm Remove trên thẻ Tab Media Menu cũ rồi Load unpacked lại từ chỗ mới.' -ForegroundColor Yellow
}

if ($NoChrome) { return }

# 5. Chrome
Step 'Mở Chrome để cài extension'
Set-Clipboard -Value $extDir
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
            "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
            "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if ($chrome) { Start-Process $chrome 'chrome://extensions' } else { Write-Host 'Không thấy Chrome, tự mở chrome://extensions nhé.' }

Write-Host @"

Còn 2 bước trong Chrome:
  1. Bật Developer mode (góc phải trên)
  2. Load unpacked -> dán đường dẫn (đã chép sẵn vào clipboard):
     $extDir
Xong, bấm Win+Alt+Q để thử. Muốn phím khác: chuột phải icon nốt nhạc > Đổi phím tắt.
"@ -ForegroundColor Green
