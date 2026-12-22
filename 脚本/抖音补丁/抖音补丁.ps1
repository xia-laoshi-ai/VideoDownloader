# 抖音补丁.ps1 —— 给「视频下载器.ps1」打/撤抖音下载补丁
# 用法：
#   应用抖音补丁.cmd              打补丁（已打过则提示，不动）
#   应用抖音补丁.cmd -Force       重新打（先撤旧补丁再打，用于补丁升级）
#   应用抖音补丁.cmd -Restore     撤掉补丁，恢复原样
# 原程序升级后：再运行一次 应用抖音补丁.cmd 即可。
#
# 实现原则：只在两个锚点处插入文本，其余字节（换行符、BOM、缩进）一律不动，
#           所以撤销后能和原文件逐字节一致。
param(
    [string]$AppPath = '',
    [switch]$Restore,
    [switch]$Force,
    [switch]$SkipSelfTest
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot                    # ...\yt-dlp\抖音补丁
$appDir = Split-Path $here -Parent       # ...\yt-dlp
if (-not $AppPath) { $AppPath = Join-Path $appDir '视频下载器.ps1' }
if (-not (Test-Path -LiteralPath $AppPath -PathType Leaf)) { throw "找不到主程序：$AppPath" }
$AppPath = (Resolve-Path -LiteralPath $AppPath).Path

$B1 = '#>>>DOUYIN-BEGIN v1'
$B2 = '#<<<DOUYIN-END v1'
$blockPattern = '(?ms)^[ \t]*#>>>DOUYIN-BEGIN[^\r\n]*(?:\r?\n)?.*?^[ \t]*#<<<DOUYIN-END[^\r\n]*(?:\r?\n)?'

function Read-AppText([string]$path, [ref]$hasBom) {
    $bytes = [IO.File]::ReadAllBytes($path)
    $hasBom.Value = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    if ($hasBom.Value) { return [Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3) }
    return [Text.Encoding]::UTF8.GetString($bytes)
}

function Write-AppText([string]$path, [string]$text, [bool]$withBom) {
    [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding($withBom)))
}

function Backup-App([string]$path) {
    $dir = Join-Path $here 'backup'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $name = [IO.Path]::GetFileNameWithoutExtension($path) + '_' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.ps1.bak'
    $dest = Join-Path $dir $name
    Copy-Item -LiteralPath $path -Destination $dest -Force
    return $dest
}

function Get-SyntaxErrors([string]$path) {
    $errs = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$errs)
    return $errs
}

$hasBom = $false
$text = Read-AppText $AppPath ([ref]$hasBom)
$isPatched = [regex]::IsMatch($text, $blockPattern)

# ---------- 撤补丁 ----------
if ($Restore) {
    if (-not $isPatched) { Write-Host '[i] 没有检测到补丁标记，主程序是原样的。' -ForegroundColor Yellow; exit 0 }
    $bak = Backup-App $AppPath
    $clean = [regex]::Replace($text, $blockPattern, '')
    Write-AppText $AppPath $clean $hasBom
    $errs = Get-SyntaxErrors $AppPath
    if ($errs -and $errs.Count -gt 0) {
        Copy-Item -LiteralPath $bak -Destination $AppPath -Force
        Write-Host '[X] 撤销后语法检查不过，已自动还原。' -ForegroundColor Red
        exit 1
    }
    Write-Host '[OK] 已撤销抖音补丁，主程序恢复原样。' -ForegroundColor Green
    Write-Host "     备份：$bak"
    exit 0
}

# ---------- 打补丁 ----------
if ($isPatched -and -not $Force) {
    Write-Host '[i] 已经打过补丁，不需要重复操作。' -ForegroundColor Yellow
    Write-Host '    重新打（补丁更新时）：加 -Force     撤掉：加 -Restore'
    exit 0
}

if ($isPatched -and $Force) {
    $text = [regex]::Replace($text, $blockPattern, '')
    Write-Host '[*] 已移除旧补丁块，准备重打。'
    $isPatched = $false
}

if ($isPatched) { throw '补丁标记状态异常，已中止，未做任何修改。' }

$nCrlf = ([regex]::Matches($text, "`r`n")).Count
$nLf = ([regex]::Matches($text, "(?<!`r)`n")).Count
$eol = if ($nCrlf -gt $nLf) { "`r`n" } else { "`n" }

$mRoot = [regex]::Match($text, '(?m)^[ \t]*\$root\s*=\s*\$PSScriptRoot[^\r\n]*(?:\r?\n|$)')
if (-not $mRoot.Success) {
    throw '找不到锚点 1（$root = $PSScriptRoot）。主程序结构变了，把这份 视频下载器.ps1 发给我，我更新补丁。'
}

$mStart = [regex]::Match($text, '(?m)^[ \t]*\$start\.Add_Click\(\{[ \t]*(?:\r?\n)[ \t]*try[ \t]*\{[ \t]*(?:\r?\n)')
if (-not $mStart.Success) {
    throw '找不到锚点 2（$start.Add_Click 里的 try {）。主程序结构变了，把这份 视频下载器.ps1 发给我，我更新补丁。'
}

# 锚点 3：yt-dlp 在中文 Windows 上按系统编码（GBK）输出，GUI 按 UTF-8 读 → 日志里文件名乱码。
# 只加一个 --encoding utf-8（必须放在 -- 之前），不改原参数表。
$mArgs = [regex]::Match($text, '(?m)^[ \t]*\$arguments\s*=\s*Download-Arguments[^\r\n]*(?:\r?\n|$)')
if (-not $mArgs.Success) {
    throw '找不到锚点 3（$arguments = Download-Arguments ...）。主程序结构变了，把这份 视频下载器.ps1 发给我，我更新补丁。'
}

$block1 = $B1 + $eol + '. (Join-Path $root ''抖音补丁\抖音补丁_核心.ps1'')' + $eol + $B2 + $eol
$block2 = '        ' + $B1 + $eol + '        if (Invoke-DouyinBranch) { return }' + $eol + '        ' + $B2 + $eol
$block3 = '        ' + $B1 + $eol + '        $arguments = $arguments.Replace(''--no-playlist '', ''--encoding utf-8 --no-playlist '')' + $eol + '        ' + $B2 + $eol

# 从后往前插入，避免偏移失效
$idx3 = $mArgs.Index + $mArgs.Length
$idx2 = $mStart.Index + $mStart.Length
$idx1 = $mRoot.Index + $mRoot.Length
$newText = $text.Substring(0, $idx3) + $block3 + $text.Substring($idx3)
$newText = $newText.Substring(0, $idx2) + $block2 + $newText.Substring($idx2)
$newText = $newText.Substring(0, $idx1) + $block1 + $newText.Substring($idx1)

$bak = Backup-App $AppPath
Write-AppText $AppPath $newText $hasBom

$errs = Get-SyntaxErrors $AppPath
if ($errs -and $errs.Count -gt 0) {
    Copy-Item -LiteralPath $bak -Destination $AppPath -Force
    Write-Host '[X] 打完补丁语法检查不过，已自动还原原文件。' -ForegroundColor Red
    foreach ($e in $errs) { Write-Host ("    L{0}: {1}" -f $e.Extent.StartLineNumber, $e.Message) }
    exit 1
}

Write-Host '[OK] 补丁已写入（只加了 9 行标记块，原有逻辑一行没改）。' -ForegroundColor Green
Write-Host "     备份：$bak"
Write-Host "     模块：$(Join-Path $here '抖音补丁_核心.ps1')"
Write-Host "     引擎：$(Join-Path $here '抖音下载.ps1')"

if (-not $SkipSelfTest -and (Test-Path -LiteralPath (Join-Path $appDir '..\下载引擎\yt-dlp.exe'))) {
    Write-Host '[*] 跑一次主程序自带的自检…'
    $outText = & (Join-Path $PSHOME 'powershell.exe') -NoProfile -ExecutionPolicy Bypass -File $AppPath -SelfTest 2>&1
    if ($outText -match 'SelfTest OK') { Write-Host '[OK] 主程序自检通过，原有功能没被改坏。' -ForegroundColor Green }
    else {
        Write-Host '[!] 自检没通过，输出如下（可把 backup 里的文件复制回来）：' -ForegroundColor Yellow
        $outText | ForEach-Object { Write-Host "    $_" }
    }
}
exit 0
