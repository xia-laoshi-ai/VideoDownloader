param([string]$Exe,[switch]$Install,[hashtable]$State=@{})
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
function Complete-Upgrade([string]$message) {
    $State.Message='正在检查抖音补丁…'
    try {
        $app=Join-Path $PSScriptRoot '视频下载器.ps1'
        foreach ($name in '抖音下载.ps1','抖音补丁_核心.ps1','抖音补丁.ps1') {
            if (!(Test-Path -LiteralPath "$PSScriptRoot\抖音补丁\$name" -PathType Leaf)) {throw "缺少 $name"}
        }
        $before=[IO.File]::ReadAllText($app)
        & "$PSScriptRoot\抖音补丁\抖音补丁.ps1" -AppPath $app -SkipSelfTest 6>$null
        if ($LASTEXITCODE -ne 0) {throw '补丁安装失败'}
        $after=[IO.File]::ReadAllText($app)
        if ([regex]::Matches($after,'#>>>DOUYIN-BEGIN').Count -ne 3 -or !$after.Contains('if (Invoke-DouyinBranch)')) {throw '补丁不完整'}
        if ($before -cne $after) {return "$message · 已补装抖音补丁，请重启软件"}
        return "$message · 抖音补丁已安装"
    } catch {return "$message · 抖音补丁检查失败：$($_.Exception.Message)"}
}
$releases='https://github.com/yt-dlp/yt-dlp/releases'
$current=[Diagnostics.FileVersionInfo]::GetVersionInfo($Exe).FileVersion
$State.Message="当前版本 $current · 正在检查稳定版…"
$page=Invoke-WebRequest "$releases/latest" -UseBasicParsing -TimeoutSec 25
$releaseUri=$page.BaseResponse.ResponseUri
if (!$releaseUri) {$releaseUri=$page.BaseResponse.RequestMessage.RequestUri}
$latest=$releaseUri.Segments[-1]
if ($latest -notmatch '^\d{4}\.\d\d\.\d\d(?:\.\d+)?$') {throw '无法确认发布版本'}
if ([version]$current -ge [version]$latest) {
    if ($Install) {return Complete-Upgrade "当前版本 $current"}
    return "当前版本 $current，无需升级。"
}
if (!$Install) {return "当前 $current · 最新 $latest，点击「升级 yt-dlp」安装。"}
$url="$releases/download/$latest"
$State.Message="正在获取 $latest 官方校验信息…"
$manifest=Invoke-WebRequest "$url/SHA2-256SUMS" -UseBasicParsing -TimeoutSec 30
$text=[Text.Encoding]::UTF8.GetString($manifest.RawContentStream.ToArray())
if ($text -notmatch '(?m)^([a-fA-F0-9]{64}) +\*?yt-dlp\.exe\r?$') {throw '未找到官方校验值'}
$expected=$Matches[1]
$temp="$Exe.$([guid]::NewGuid().ToString('N')).tmp"
try {
    $State.Message="正在下载 $latest…"
    Invoke-WebRequest "$url/yt-dlp.exe" -UseBasicParsing -OutFile $temp -TimeoutSec 120
    $State.Message='正在验证文件和版本…'
    if ((Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash -ne $expected) {throw '文件校验失败'}
    if ([Diagnostics.FileVersionInfo]::GetVersionInfo($temp).FileVersion -ne $latest) {throw '版本校验失败'}
    if ([Diagnostics.FileVersionInfo]::GetVersionInfo($Exe).FileVersion -ne $current) {throw '本地版本已变化，请重新检查'}
    [IO.File]::Replace($temp,$Exe,"$Exe.previous")
    Complete-Upgrade "升级完成 · $latest"
} finally {
    if ([IO.File]::Exists($temp)) {[IO.File]::Delete($temp)}
}
