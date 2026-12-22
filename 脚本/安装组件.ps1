param([string]$Exe,[hashtable]$State=@{})
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$dir=Split-Path $Exe -Parent
[void][IO.Directory]::CreateDirectory($dir)
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Get-VerifiedAsset($url,$list,$name,$target) {
    $response=Invoke-WebRequest "$url/$list" -UseBasicParsing -TimeoutSec 30
    $text=[Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray())
    if ($text -notmatch "(?m)^([a-fA-F0-9]{64}) +\*?$([regex]::Escape($name))\r?$") {throw '缺少组件校验值'}
    $expected=$Matches[1]
    $client=New-Object Net.WebClient
    try {$client.DownloadFile("$url/$name",$target)} finally {$client.Dispose()}
    if ((Get-FileHash -LiteralPath $target).Hash -ne $expected) {throw '组件校验失败，请重试'}
}
$temp=Join-Path $dir ([guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temp)
try {
    if (!(Test-Path -LiteralPath $Exe)) {
        $State.Message='正在安装 yt-dlp…'
        Get-VerifiedAsset 'https://github.com/yt-dlp/yt-dlp/releases/latest/download' 'SHA2-256SUMS' 'yt-dlp.exe' "$temp\yt-dlp.exe"
        [IO.File]::Move("$temp\yt-dlp.exe",$Exe)
    }
    $missing=@('ffmpeg.exe','ffprobe.exe') | Where-Object {![IO.File]::Exists("$dir\$_")}
    if ($missing) {
        $State.Message='正在安装 FFmpeg，首次下载可能需要几分钟…'
        Get-VerifiedAsset 'https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/download/latest' 'checksums.sha256' 'ffmpeg-master-latest-win64-gpl.zip' "$temp\ffmpeg.zip"
        $zip=[IO.Compression.ZipFile]::OpenRead("$temp\ffmpeg.zip")
        try {
            foreach ($name in $missing) {
                $entry=$zip.GetEntry("ffmpeg-master-latest-win64-gpl/bin/$name")
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,"$temp\$name")
                [IO.File]::Move("$temp\$name","$dir\$name")
            }
        } finally {$zip.Dispose()}
    }
    '组件已就绪，可以开始下载。'
} finally {
    foreach ($name in 'ffmpeg.zip','yt-dlp.exe','ffprobe.exe','ffmpeg.exe') {[IO.File]::Delete("$temp\$name")}
    [IO.Directory]::Delete($temp)
}
