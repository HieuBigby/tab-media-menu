# Biên dịch AudioHost.cs bằng csc.exe có sẵn trong Windows (không cần cài thêm gì).
#   build.ps1 -Out <đường dẫn TabMediaHost.exe>
param([Parameter(Mandatory = $true)][string]$Out)

$ErrorActionPreference = 'Stop'
$net = @("$env:windir\Microsoft.NET\Framework64\v4.0.30319", "$env:windir\Microsoft.NET\Framework\v4.0.30319") |
    Where-Object { Test-Path "$_\csc.exe" } | Select-Object -First 1
if (-not $net) { throw 'Không thấy csc.exe của .NET Framework 4' }
$winmd = "$env:windir\System32\WinMetadata"

$refs = "$winmd\Windows.Foundation.winmd", "$winmd\Windows.Media.winmd", "$winmd\Windows.Storage.winmd",
        "$net\System.Runtime.dll", "$net\System.Runtime.WindowsRuntime.dll", "$net\System.Runtime.InteropServices.WindowsRuntime.dll",
        "$net\System.Drawing.dll", "$net\System.Web.Extensions.dll", "$net\System.Core.dll"
$log = & "$net\csc.exe" /nologo /codepage:65001 /optimize /platform:anycpu /target:exe "/out:$Out" ($refs | ForEach-Object { "/reference:$_" }) (Join-Path $PSScriptRoot 'AudioHost.cs')
if ($LASTEXITCODE -ne 0) { throw "Biên dịch lỗi:`n$($log -join "`n")" }
