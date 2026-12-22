param([hashtable]$State=@{})
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$releases='https://github.com/xia-laoshi-ai/VideoDownloader/releases'
$current=[version][IO.File]::ReadAllText("$PSScriptRoot\version.txt").Trim()
$State.Message="软件 $current · 正在检查 GitHub 最新稳定版…"
$manifest=Invoke-RestMethod "$releases/latest/download/update.json" -TimeoutSec 25
if ($manifest.version -notmatch '^\d+\.\d+\.\d+$' -or $manifest.sha256 -notmatch '^[0-9a-f]{64}$') {throw '发布清单格式错误'}
$latest=[version]$manifest.version
if ($latest -le $current) {return "软件 $current 已是最新版。"}
$State.Message="正在下载软件 $latest…"
$work=Join-Path $PSScriptRoot ('99_Build_Temp\app-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$package="$work\VideoDownloader.zip"
Invoke-WebRequest "$releases/download/v$latest/VideoDownloader.zip" -UseBasicParsing -OutFile $package -TimeoutSec 90
if ((Get-FileHash -LiteralPath $package).Hash -ne $manifest.sha256) {throw '升级包校验失败，未安装'}
$State.Message='正在核对软件文件…'
$zip=[IO.Compression.ZipFile]::OpenRead($package)
$files=@('Behance.mjs','安装组件.ps1','升级软件.ps1','更新引擎.ps1','抖音补丁\抖音下载.ps1','抖音补丁\抖音补丁.ps1','抖音补丁\抖音补丁_核心.ps1','视频下载器.ps1','version.txt')
try {
    foreach ($file in $files) {
        $entry=$zip.GetEntry('脚本/'+$file.Replace('\','/'))
        if (!$entry -or !$entry.Length) {throw "升级包缺少 $file"}
        $target=Join-Path $work $file
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$target)
        if ($file.EndsWith('.ps1')) {
            $errors=$null
            [void][Management.Automation.Language.Parser]::ParseFile($target,[ref]$null,[ref]$errors)
            if ($errors) {throw "脚本验证失败：$file"}
        }
    }
} finally {$zip.Dispose()}
if ([IO.File]::ReadAllText("$work\version.txt").Trim() -ne "$latest") {throw '版本不匹配'}
$lock=[IO.File]::Open("$PSScriptRoot\99_Build_Temp\升级锁",'OpenOrCreate','ReadWrite','None')
$changed=New-Object 'Collections.Generic.Stack[string]'
try {
    if ([IO.File]::ReadAllText("$PSScriptRoot\version.txt").Trim() -ne "$current") {throw '版本已变化，请重新打开软件'}
    foreach ($file in $files) {
        [IO.File]::Replace("$work\$file","$PSScriptRoot\$file","$work\$file.previous")
        $changed.Push($file)
    }
} catch {
    foreach ($file in $changed) {[IO.File]::Replace("$work\$file.previous","$PSScriptRoot\$file","$work\$file.failed")}
    throw
} finally {$lock.Dispose()}
"软件已升级至 $latest，请重新打开下载器。"
