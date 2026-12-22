$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem
$out=Join-Path $PSScriptRoot 'dist'
[void][IO.Directory]::CreateDirectory($out)
$exe="$out\yt-dlp.exe"
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /optimize+ "/win32icon:$PSScriptRoot\启动器\app.ico" "/out:$exe" "$PSScriptRoot\启动器\Launcher.cs"
if ($LASTEXITCODE) {throw '启动器编译失败'}
$files=@('Behance.mjs','安装组件.ps1','升级软件.ps1','更新引擎.ps1','抖音补丁\抖音下载.ps1','抖音补丁\抖音补丁.ps1','抖音补丁\抖音补丁_核心.ps1','视频下载器.ps1','version.txt')
$path="$out\VideoDownloader.zip"
$stream=[IO.File]::Create($path)
$zip=New-Object IO.Compression.ZipArchive($stream,[IO.Compression.ZipArchiveMode]::Create)
try {
    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$exe,'yt-dlp.exe')
    foreach ($file in $files) {
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,"$PSScriptRoot\脚本\$file",'脚本/'+$file.Replace('\','/'))
    }
} finally {$zip.Dispose(); $stream.Dispose()}
@{version=[IO.File]::ReadAllText("$PSScriptRoot\脚本\version.txt").Trim();sha256=(Get-FileHash $path).Hash} | ConvertTo-Json | Set-Content "$out\update.json" -Encoding ascii

