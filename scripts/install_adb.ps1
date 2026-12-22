param(
    [string]$Target = "",
    [string]$ZipPath = "",
    [string]$Adb = ""
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if ([string]::IsNullOrWhiteSpace($ZipPath)) {
    $ZipPath = Join-Path (Split-Path -Parent $scriptDir) "dist\WatchZero-GW7-v2.2.zip"
}
if (!(Test-Path $ZipPath)) {
    throw "找不到模块包: $ZipPath"
}

if ([string]::IsNullOrWhiteSpace($Adb)) {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) {
        $Adb = $cmd.Source
    } elseif (Test-Path "D:\AndroidBuild\sdk\platform-tools\adb.exe") {
        $Adb = "D:\AndroidBuild\sdk\platform-tools\adb.exe"
    } elseif (Test-Path "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe") {
        $Adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
    } else {
        throw "未找到 adb，请先安装 platform-tools 或通过 -Adb 指定 adb.exe 路径"
    }
}

if (![string]::IsNullOrWhiteSpace($Target)) {
    & $Adb connect $Target 2>&1 | Out-Host
}

$argsBase = @()
if (![string]::IsNullOrWhiteSpace($Target)) {
    $argsBase = @("-s", $Target)
}

Write-Host "推送 WatchZero（零界）v2.2 模块到手表 /data/local/tmp/ ..."
& $Adb @argsBase push $ZipPath /data/local/tmp/watchzero_gw7.zip
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "通过 KernelSU / BakaSU / Magisk 安装模块..."
$installCmd = @'
set -e
if [ -x /data/adb/ksud ]; then
  /data/adb/ksud module install /data/local/tmp/watchzero_gw7.zip
elif command -v ksud >/dev/null 2>&1; then
  ksud module install /data/local/tmp/watchzero_gw7.zip
elif command -v magisk >/dev/null 2>&1; then
  magisk --install-module /data/local/tmp/watchzero_gw7.zip
else
  echo "未找到 ksud/magisk 命令行，已保存到 /sdcard/Download/WatchZero-GW7-v2.2.zip，请打开管理器手动安装。"
  cp /data/local/tmp/watchzero_gw7.zip /sdcard/Download/WatchZero-GW7-v2.2.zip
fi
rm -f /data/local/tmp/watchzero_gw7.zip
'@ -replace "`r`n", "`n"

$installCmd | & $Adb @argsBase shell su
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "安装完成！重启手表后可查看日志："
Write-Host "  adb shell su -c 'cat /data/adb/watchzero_boot.log'"
Write-Host "  adb shell su -c 'cat /data/adb/watchzero_antibrick.log'"
