$ErrorActionPreference='Stop'
$dir=Join-Path $PSScriptRoot ('99_Build_Temp\patch-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
Copy-Item "$PSScriptRoot\更新引擎.ps1","$PSScriptRoot\视频下载器.ps1" $dir
[void][IO.Directory]::CreateDirectory("$dir\抖音补丁")
Copy-Item "$PSScriptRoot\抖音补丁\*.ps1" "$dir\抖音补丁"
$exe=Join-Path $PSScriptRoot '..\下载引擎\yt-dlp.exe'
$version=[Diagnostics.FileVersionInfo]::GetVersionInfo($exe).FileVersion
function Invoke-WebRequest {return @{BaseResponse=@{ResponseUri=[uri]"https://github.com/releases/tag/$version"}}}
$app="$dir\视频下载器.ps1"
$original=(Get-FileHash $app).Hash
& "$dir\抖音补丁\抖音补丁.ps1" -Restore -SkipSelfTest *> $null
$clean=(Get-FileHash $app).Hash
if ($clean -eq $original) {throw '测试副本未撤补丁'}
& "$dir\更新引擎.ps1" -Exe $exe
if ((Get-FileHash $app).Hash -ne $clean) {throw '检查更新发生写入'}
& "$dir\更新引擎.ps1" -Exe $exe -Install
if ((Get-FileHash $app).Hash -ne $original) {throw '补装未恢复原有脚本'}
& "$dir\更新引擎.ps1" -Exe $exe -Install
if ((Get-FileHash $app).Hash -ne $original) {throw '重复安装改变了脚本'}
