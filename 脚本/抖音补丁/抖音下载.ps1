<#
  抖音下载.ps1 —— 贴链接自动下载抖音视频
  原理：用真实 Chrome 打开视频页，让页面自己跑 JS 拿到播放地址，再下载。
  用法：
    双击「抖音下载.cmd」→ 自动读取剪贴板里的抖音链接
    或  powershell -File 抖音下载.ps1 "https://www.douyin.com/user/xxx?modal_id=123"
  可选参数：
    -OutDir "D:\目录"   保存到指定目录（默认读同目录 保存目录.txt，没写就用桌面）
    -ParseOnly          只解析链接，不下载（用来确认能不能认出视频 ID）
    -Visible            直接开可见浏览器窗口（默认无头，拿不到地址才自动转可见）
#>
param(
    [Parameter(Position = 0)][string]$Url = '',
    [string]$OutDir = '',
    [switch]$ParseOnly,
    [switch]$Visible,
    [int]$DebugPort = 9333,
    [int]$LoadWaitSeconds = 14
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
try { Add-Type -AssemblyName System.Net.Http -ErrorAction SilentlyContinue } catch {}

$root = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$CHROME_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'

function Write-Step([string]$msg) { Write-Host "[*] $msg" -ForegroundColor Cyan }
function Write-Ok([string]$msg) { Write-Host "[OK] $msg" -ForegroundColor Green }
function Write-Warn2([string]$msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }
function Write-Err2([string]$msg) { Write-Host "[X] $msg" -ForegroundColor Red }

# ---------- 1. 取输入 ----------
if (-not $Url) {
    try { $Url = (Get-Clipboard -Raw -ErrorAction Stop) } catch { $Url = '' }
    if ($Url) { Write-Step "已从剪贴板取到链接" }
}
while (-not $Url) { $Url = Read-Host '粘贴抖音链接（或整段分享文字），回车' }
$Url = $Url.Trim()

# ---------- 2. 保存目录 ----------
if (-not $OutDir) {
    $cfg = Join-Path $root '保存目录.txt'
    if (Test-Path $cfg) {
        $OutDir = (Get-Content $cfg -Raw -Encoding UTF8).Trim()
    }
}
if (-not $OutDir) { $OutDir = Join-Path $env:USERPROFILE 'Desktop' }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# ---------- 3. 解析视频 ID ----------
function Resolve-ShortLink([string]$link) {
    $req = [Net.HttpWebRequest]::Create($link)
    $req.AllowAutoRedirect = $false
    $req.UserAgent = $CHROME_UA
    $req.Timeout = 15000
    $resp = $null
    try { $resp = $req.GetResponse() }
    catch [Net.WebException] { if ($_.Exception.Response) { $resp = $_.Exception.Response } }
    if ($resp) {
        $loc = $resp.Headers['Location']
        $resp.Close()
        if ($loc) { return $loc }
    }
    return $null
}

function Get-VideoIds([string]$text) {
    $ids = New-Object 'System.Collections.Generic.List[string]'
    $patterns = @(
        'modal_id=(\d{15,25})',
        'douyin\.com/video/(\d{15,25})',
        'share/video/(\d{15,25})',
        'aweme_id=(\d{15,25})'
    )
    foreach ($p in $patterns) {
        foreach ($m in [regex]::Matches($text, $p)) {
            $v = $m.Groups[1].Value
            if (-not $ids.Contains($v)) { $ids.Add($v) }
        }
    }
    # 短链 v.douyin.com/xxxx → 跟一次跳转
    foreach ($m in [regex]::Matches($text, 'https?://v\.douyin\.com/[A-Za-z0-9_\-]+/?')) {
        $short = $m.Value
        Write-Step "解析短链 $short"
        $real = Resolve-ShortLink $short
        if ($real) {
            Write-Step "  → $real"
            foreach ($m2 in [regex]::Matches($real, '/video/(\d{15,25})')) {
                $v = $m2.Groups[1].Value
                if (-not $ids.Contains($v)) { $ids.Add($v) }
            }
        } else {
            Write-Warn2 "  短链没跟出跳转地址（可能被墙或需要代理）"
        }
    }
    if ($ids.Count -eq 0) {
        foreach ($m in [regex]::Matches($text, '(?<!\d)(\d{19})(?!\d)')) {
            $v = $m.Groups[1].Value
            if (-not $ids.Contains($v)) { $ids.Add($v) }
        }
    }
    return , $ids
}

$ids = Get-VideoIds $Url
if ($ids.Count -eq 0) {
    Write-Err2 '链接里没找到抖音视频 ID。请确认复制的是视频页链接（含 /video/数字 或 modal_id=数字）'
    exit 1
}
Write-Ok ("识别到 {0} 个视频 ID: {1}" -f $ids.Count, ($ids -join ', '))
if ($ParseOnly) { Write-Step '只解析模式，结束。'; exit 0 }

# ---------- 4. 找浏览器 ----------
function Find-Browser {
    $cands = @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
    )
    foreach ($c in $cands) { if ($c -and (Test-Path $c)) { return $c } }
    foreach ($k in @('chrome.exe', 'msedge.exe')) {
        $key = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$k"
        if (Test-Path $key) {
            $p = (Get-ItemProperty $key).'(default)'
            if ($p -and (Test-Path $p)) { return $p.Trim('"') }
        }
    }
    return $null
}

$exe = Find-Browser
if (-not $exe) { Write-Err2 '没找到 Chrome 或 Edge，请先装一个'; exit 1 }
Write-Step "浏览器: $exe"

# ---------- 5. CDP 小客户端 ----------
$script:ws = $null
$script:cdpId = 0
$script:events = New-Object 'System.Collections.Generic.List[object]'
$script:ct = [Threading.CancellationToken]::None
$script:rxTask = $null
$script:rxBuf = $null
$script:rxSb = $null

function Invoke-CdpRaw([string]$json) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $seg = New-Object 'System.ArraySegment[byte]' -ArgumentList @(, $bytes)
    $script:ws.SendAsync($seg, [Net.WebSockets.WebSocketMessageType]::Text, $true, $script:ct).Wait()
}

# 关键：接收任务必须复用。超时只代表"还没收完"，不能丢弃挂起的 ReceiveAsync，
# 否则下一次再发起会抛 InvalidOperationException(There is already one outstanding 'ReceiveAsync')。
function Receive-Cdp([int]$timeoutMs) {
    if (-not $script:rxSb) { $script:rxSb = New-Object Text.StringBuilder }
    $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
    while ($true) {
        if (-not $script:rxTask) {
            $script:rxBuf = New-Object byte[] 131072
            $seg = New-Object 'System.ArraySegment[byte]' -ArgumentList @(, $script:rxBuf)
            try { $script:rxTask = $script:ws.ReceiveAsync($seg, $script:ct) }
            catch { return $null }
        }
        $remain = [int]($deadline - [DateTime]::UtcNow).TotalMilliseconds
        if ($remain -lt 0) { $remain = 0 }
        $done = $false
        try { $done = $script:rxTask.Wait($remain) } catch { $script:rxTask = $null; return $null }
        if (-not $done) { return $null }
        $res = $script:rxTask.Result
        $script:rxTask = $null
        if ($res.MessageType -eq [Net.WebSockets.WebSocketMessageType]::Close) { return $null }
        [void]$script:rxSb.Append([Text.Encoding]::UTF8.GetString($script:rxBuf, 0, $res.Count))
        if ($res.EndOfMessage) {
            $s = $script:rxSb.ToString()
            [void]$script:rxSb.Clear()
            return $s
        }
        if ([DateTime]::UtcNow -ge $deadline) { return $null }
    }
}

function Invoke-Cdp([string]$method, $params, [int]$timeoutMs = 20000) {
    $script:cdpId++
    $id = $script:cdpId
    $payload = @{ id = $id; method = $method }
    if ($null -ne $params) { $payload.params = $params }
    Invoke-CdpRaw ($payload | ConvertTo-Json -Depth 12 -Compress)
    $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
    while ([DateTime]::UtcNow -lt $deadline) {
        $raw = Receive-Cdp 1500
        if (-not $raw) { continue }
        $msg = $null
        try { $msg = $raw | ConvertFrom-Json } catch { continue }
        if ($msg.method) { $script:events.Add($msg); continue }
        if ($msg.id -eq $id) { return $msg }
    }
    return $null
}

function Drain-Events([int]$ms) {
    $deadline = [DateTime]::UtcNow.AddMilliseconds($ms)
    while ([DateTime]::UtcNow -lt $deadline) {
        $raw = Receive-Cdp 800
        if (-not $raw) { continue }
        try { $msg = $raw | ConvertFrom-Json } catch { continue }
        if ($msg.method) { $script:events.Add($msg) }
    }
}

function Start-Browser([bool]$headless, [string]$profile) {
    $argList = @(
        '--no-first-run', '--no-default-browser-check', '--disable-gpu',
        '--disable-background-networking', '--remote-allow-origins=*',
        "--user-data-dir=$profile", "--remote-debugging-port=$DebugPort",
        '--window-size=1280,900', '--autoplay-policy=no-user-gesture-required',
        # 关键：抖音页面会自动播放，浏览器不静音就会把原声放出来（声音来自网页播放，不是下载的文件）
        '--mute-audio'
    )
    if ($headless) { $argList = @('--headless=new') + $argList }
    return Start-Process -FilePath $exe -ArgumentList $argList -PassThru
}

function Wait-Devtools([int]$seconds) {
    $deadline = [DateTime]::UtcNow.AddSeconds($seconds)
    while ([DateTime]::UtcNow -lt $deadline) {
        try {
            $v = Invoke-RestMethod -Uri "http://127.0.0.1:$DebugPort/json/version" -TimeoutSec 3
            if ($v.webSocketDebuggerUrl) { return $true }
        } catch {}
        Start-Sleep -Milliseconds 500
    }
    return $false
}

function Stop-Browser($proc) {
    try {
        if ($script:ws) { $script:ws.Dispose(); $script:ws = $null }
    } catch {}
    try { if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } } catch {}
    Start-Sleep -Milliseconds 500
}

# ---------- 6. 打开页面拿候选地址 ----------
$probeJs = @'
(function () {
  var out = [];
  function push(u) { if (u && u.indexOf('http') === 0 && out.indexOf(u) < 0) out.push(u); }
  var vs = document.querySelectorAll('video');
  for (var i = 0; i < vs.length; i++) { push(vs[i].currentSrc); push(vs[i].src); }
  try {
    var rs = performance.getEntriesByType('resource');
    for (var j = 0; j < rs.length; j++) {
      var n = rs[j].name || '';
      if (/douyinvod|\.mp4|\/play\/|video_id=|mime_type=video/.test(n)) push(n);
    }
  } catch (e) {}
  var html = document.documentElement.outerHTML;
  var m = html.match(/https?:\/\/[^"'\s<>\\]+(?:douyinvod|\/play\/|\.mp4)[^"'\s<>\\]*/g) || [];
  for (var k = 0; k < m.length; k++) push(m[k].replace(/\\u002F/g, '/'));
  return JSON.stringify({ title: document.title, urls: out.slice(0, 40) });
})()
'@

function Get-Candidates([string]$url, [bool]$headless) {
    # 浏览器缓存放在本机 AppData，跟工具目录解耦：整个工具包可以直接拷到别的电脑
    $base = $env:LOCALAPPDATA; if (-not $base) { $base = $env:TEMP }
    $profile = Join-Path $base 'DouyinDownloadPatch\profile'
    if (-not (Test-Path $profile)) { New-Item -ItemType Directory -Path $profile -Force | Out-Null }
    $proc = Start-Browser $headless $profile
    if (-not (Wait-Devtools 25)) { Stop-Browser $proc; return $null }

    $targetUrl = "http://127.0.0.1:$DebugPort/json/new?url=" + [Uri]::EscapeDataString('about:blank')
    try { $target = Invoke-RestMethod -Method Put -Uri $targetUrl -TimeoutSec 10 }
    catch {
        Write-Warn2 ('建标签页失败: ' + $_.Exception.Message)
        Stop-Browser $proc
        return $null
    }
    $script:ws = New-Object Net.WebSockets.ClientWebSocket
    try { $script:ws.ConnectAsync([Uri]$target.webSocketDebuggerUrl, $script:ct).Wait() }
    catch {
        Write-Warn2 ('连不上浏览器调试口: ' + $_.Exception.Message)
        Stop-Browser $proc
        return $null
    }
    $script:events.Clear()

    [void](Invoke-Cdp 'Network.enable' $null)
    [void](Invoke-Cdp 'Page.enable' $null)
    [void](Invoke-Cdp 'Runtime.enable' $null)
    [void](Invoke-Cdp 'Page.navigate' @{ url = $url })

    $title = ''
    $urls = New-Object 'System.Collections.Generic.List[string]'

    Write-Step "页面加载中（最多 ${LoadWaitSeconds}s）…"
    Drain-Events ([int]($LoadWaitSeconds * 1000))
    $res = Invoke-Cdp 'Runtime.evaluate' @{ expression = $probeJs; returnByValue = $true; awaitPromise = $true }
    if ($res -and $res.result -and $res.result.result -and $res.result.result.value) {
        try {
            $data = $res.result.result.value | ConvertFrom-Json
            $title = $data.title
            foreach ($u in $data.urls) { if (-not $urls.Contains($u)) { $urls.Add($u) } }
        } catch {}
    }

    if ($urls.Count -eq 0) {
        Write-Warn2 '第一遍没抓到播放地址，刷新一次再试'
        [void](Invoke-Cdp 'Page.reload' @{ ignoreCache = $true })
        Drain-Events 12000
        $res2 = Invoke-Cdp 'Runtime.evaluate' @{ expression = $probeJs; returnByValue = $true; awaitPromise = $true }
        if ($res2 -and $res2.result -and $res2.result.result -and $res2.result.result.value) {
            try {
                $data2 = $res2.result.result.value | ConvertFrom-Json
                if ($data2.title -and -not $title) { $title = $data2.title }
                foreach ($u in $data2.urls) { if (-not $urls.Contains($u)) { $urls.Add($u) } }
            } catch {}
        }
    }
    # 网络事件里再捞一遍
    foreach ($e in $script:events) {
        if ($e.method -eq 'Network.responseReceived' -and $e.params.response) {
            $u = $e.params.response.url
            if ($u -match 'douyinvod|\.mp4|/play/|video_id=') { if (-not $urls.Contains($u)) { $urls.Add($u) } }
        }
        if ($e.method -eq 'Network.requestWillBeSent' -and $e.params.request) {
            $u = $e.params.request.url
            if ($u -match 'douyinvod|\.mp4|/play/|video_id=') { if (-not $urls.Contains($u)) { $urls.Add($u) } }
        }
    }

    # 取 cookie（给 /aweme/v1/play/ 这类地址用）
    $cookieHeader = ''
    $ck = Invoke-Cdp 'Network.getAllCookies' $null
    if ($ck -and $ck.result -and $ck.result.cookies) {
        $parts = @()
        foreach ($c in $ck.result.cookies) {
            if ($c.domain -match 'douyin') { $parts += ($c.name + '=' + $c.value) }
        }
        if ($parts.Count -gt 0) { $cookieHeader = ($parts -join '; ') }
    }

    return @{ Title = $title; Urls = $urls; Cookie = $cookieHeader; Proc = $proc; Headless = $headless }
}

# 找 ffmpeg：工具包根目录（本脚本在 抖音补丁\ 子目录，往上一层找）> 同目录 > PATH
function Find-Ffmpeg {
    $dirs = @((Join-Path $root '..\..\下载引擎'), $root, (Split-Path $root -Parent))
    foreach ($d in $dirs) {
        if (-not $d) { continue }
        $p = Join-Path $d 'ffmpeg.exe'
        if (Test-Path $p) { return $p }
    }
    $cmd = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

# 用 ffmpeg 把无声画面 + 独立音轨合成一个 mp4（-c copy，不重编码，几秒完成）
function Merge-Av([string]$video, [string]$audio, [string]$dest, [string]$ffmpeg) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $ffmpeg
    $psi.Arguments = '-hide_banner -loglevel error -y -i "' + $video + '" -i "' + $audio + '" -map 0:v:0 -map 1:a:0 -c copy -shortest "' + $dest + '"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardOutput = $true
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    try { $proc = [Diagnostics.Process]::Start($psi) } catch { Write-Warn2 ('  起不来 ffmpeg: ' + $_.Exception.Message); return $false }
    $err = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit(180000) | Out-Null
    if ($proc.ExitCode -ne 0 -or -not (Test-Path $dest) -or (Get-Item $dest).Length -lt 100KB) {
        if ($err) { Write-Warn2 ('  ffmpeg: ' + $err.Trim().Split("`n")[0]) }
        return $false
    }
    return $true
}
# ---------- 7. 下载 ----------
# 问一个直链的体积：先 HEAD，不行就用 Range 读 Content-Range 里的总长度
function Get-UrlSize([string]$u, [string]$cookie) {
    $client = $null
    try {
        $client = New-Object System.Net.Http.HttpClient
        $client.Timeout = [TimeSpan]::FromSeconds(15)
        $req = New-Object System.Net.Http.HttpRequestMessage([Net.Http.HttpMethod]::Head, $u)
        [void]$req.Headers.TryAddWithoutValidation('User-Agent', $CHROME_UA)
        [void]$req.Headers.TryAddWithoutValidation('Referer', 'https://www.douyin.com/')
        if ($cookie) { [void]$req.Headers.TryAddWithoutValidation('Cookie', $cookie) }
        $resp = $client.SendAsync($req).Result
        if ($resp.IsSuccessStatusCode -and $resp.Content.Headers.ContentLength) {
            return [int64]$resp.Content.Headers.ContentLength
        }
        $req2 = New-Object System.Net.Http.HttpRequestMessage([Net.Http.HttpMethod]::Get, $u)
        [void]$req2.Headers.TryAddWithoutValidation('User-Agent', $CHROME_UA)
        [void]$req2.Headers.TryAddWithoutValidation('Referer', 'https://www.douyin.com/')
        [void]$req2.Headers.TryAddWithoutValidation('Range', 'bytes=0-0')
        if ($cookie) { [void]$req2.Headers.TryAddWithoutValidation('Cookie', $cookie) }
        $resp2 = $client.SendAsync($req2).Result
        if ($resp2.Content.Headers.ContentRange -and $resp2.Content.Headers.ContentRange.Length) {
            return [int64]$resp2.Content.Headers.ContentRange.Length
        }
        if ($resp2.Content.Headers.ContentLength) { return [int64]$resp2.Content.Headers.ContentLength }
        return [int64]0
    } catch { return [int64]0 }
    finally { if ($client) { try { $client.Dispose() } catch {} } }
}

function Save-Url([string]$u, [string]$dest, [string]$cookie) {
    
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromMinutes(15)
    $req = New-Object Net.Http.HttpRequestMessage([Net.Http.HttpMethod]::Get, $u)
    [void]$req.Headers.TryAddWithoutValidation('User-Agent', $CHROME_UA)
    [void]$req.Headers.TryAddWithoutValidation('Referer', 'https://www.douyin.com/')
    [void]$req.Headers.TryAddWithoutValidation('Accept', '*/*')
    if ($cookie) { [void]$req.Headers.TryAddWithoutValidation('Cookie', $cookie) }
    $resp = $null
    try { $resp = $client.SendAsync($req, [Net.Http.HttpCompletionOption]::ResponseHeadersRead).Result }
    catch { Write-Warn2 ("  请求失败: " + $_.Exception.Message); return $false }
    if (-not $resp.IsSuccessStatusCode) {
        Write-Warn2 ("  HTTP " + [int]$resp.StatusCode + " — " + $u.Substring(0, [Math]::Min(90, $u.Length)))
        return $false
    }
    $len = 0
    if ($resp.Content.Headers.ContentLength) { $len = [int64]$resp.Content.Headers.ContentLength }
    $stream = $resp.Content.ReadAsStreamAsync().Result
    $fs = [IO.File]::Create($dest)
    try {
        $buf = New-Object byte[] 262144
        $total = [int64]0
        $lastPrint = [DateTime]::UtcNow
        while (($n = $stream.Read($buf, 0, $buf.Length)) -gt 0) {
            $fs.Write($buf, 0, $n)
            $total += $n
            if ((([DateTime]::UtcNow - $lastPrint).TotalSeconds -gt 1)) {
                $lastPrint = [DateTime]::UtcNow
                if ([Console]::IsOutputRedirected) {
                    [Console]::WriteLine("DY_BYTES $total $len")
                    continue
                }
                if ($len -gt 0) {
                    Write-Host ("    下载 {0:N1} MB / {1:N1} MB" -f ($total / 1MB), ($len / 1MB)) -NoNewline
                    Write-Host "`r" -NoNewline
                } else {
                    Write-Host ("    下载 {0:N1} MB" -f ($total / 1MB)) -NoNewline
                    Write-Host "`r" -NoNewline
                }
            }
        }
        Write-Host (' ' * 60) -NoNewline
        Write-Host "`r" -NoNewline
    } finally {
        $fs.Close(); $stream.Close(); $resp.Dispose(); $client.Dispose()
    }
    if ((Get-Item $dest).Length -lt 100KB) { return $false }
    return $true
}

function Safe-FileName([string]$name, [string]$fallback) {
    $n = $name -replace ' - 抖音.*$', ''
    $n = $n -replace '[\\/:*?"<>|\r\n\t]', ' '
    $n = $n.Trim()
    if (-not $n) { $n = $fallback }
    if ($n.Length -gt 80) { $n = $n.Substring(0, 80) }
    return $n
}

function Unique-Path([string]$dir, [string]$base, [string]$ext) {
    $p = Join-Path $dir ($base + $ext)
    $i = 2
    while (Test-Path $p) {
        $p = Join-Path $dir ($base + "_v$i" + $ext)
        $i++
    }
    return $p
}

# ---------- 8. 主流程 ----------
$okCount = 0
$failCount = 0
foreach ($id in $ids) {
    $pageUrl = "https://www.douyin.com/video/$id"
    Write-Step "打开 $pageUrl"
    $ctx = $null
    try {
        $ctx = Get-Candidates $pageUrl (-not $Visible)
        if ($ctx) { $cands = $ctx.Urls } else { $cands = New-Object 'System.Collections.Generic.List[string]' }
        if ($cands.Count -eq 0 -and (-not $Visible)) {
            Write-Warn2 '无头模式没拿到地址，换可见窗口重试（可能需要登录/过验证）'
            Stop-Browser $ctx.Proc
            Start-Sleep -Seconds 1
            $ctx = Get-Candidates $pageUrl $false
            if ($ctx) { $cands = $ctx.Urls } else { $cands = New-Object 'System.Collections.Generic.List[string]' }
            if (-not $ctx) {
                Write-Err2 '浏览器起不来（可能是安全软件拦截，或 Chrome 被占用）。'
                $failCount++
                continue
            }
            if (-not $cands -or $cands.Count -eq 0) {
                Write-Warn2 '浏览器窗口已打开：如果出现验证码/登录框，请在窗口里点掉或扫码登录，然后按一下播放。'
                Write-Warn2 '脚本每 10 秒重试一次，最多等 60 秒…'
                for ($k = 0; $k -lt 6; $k++) {
                    Start-Sleep -Seconds 10
                    $script:events.Clear()
                    $res = Invoke-Cdp 'Runtime.evaluate' @{ expression = $probeJs; returnByValue = $true }
                    if (-not $res) { continue }
                    if ($res.result -and $res.result.result -and $res.result.result.value) {
                        try {
                            $data = $res.result.result.value | ConvertFrom-Json
                            if ($data.title -and -not $ctx.Title) { $ctx.Title = $data.title }
                            foreach ($u in $data.urls) { if (-not $cands.Contains($u)) { $cands.Add($u) } }
                        } catch {}
                    }
                    if ($cands.Count -gt 0) { Write-Ok '抓到了'; break }
                    Write-Step ("  已等 {0} 秒，还没抓到…" -f (($k + 1) * 10))
                }
            }
        }

        if (-not $cands -or $cands.Count -eq 0) {
            Write-Err2 "没拿到播放地址（ID $id）。可能是：没登录抖音 / 出现验证码 / 网络被代理挡了"
            $failCount++
            continue
        }
        Write-Step ("候选地址 {0} 个，开始试下载" -f $cands.Count)

        # 优先挑真正的视频直链：douyinvod（抖音视频 CDN）> 带 mime_type/video_id 的 > 其他
        # 排除站点静态资源（douyin-pc-web.douyinstatic.com/obj/... 里的 uuu_265.mp4 之类）
        $all = @($cands | Where-Object { $_ -notmatch 'douyinstatic\.com/(obj|aweme/static)' -and $_ -notmatch 'media-audio|douyin_pc_client\.mp4|bytednsdoc\.com' })
        # 只认真正的视频轨（media-video）；纯音频轨/客户端宣传片一律排除，避免下到只有声音的 mp4
        $videoOnly = @($all | Where-Object { $_ -match 'media-video' })
        if ($videoOnly.Count -gt 0) { $all = $videoOnly }
        $tier1 = @($all | Where-Object { $_ -match 'douyinvod|douyinstatic\.com/aweme/v1/play' })
        $tier2 = @($all | Where-Object { $_ -match 'mime_type=video|video_id=|/play/' })
        $tier3 = @($all | Where-Object { $_ -match '\.mp4' })
        $sorted = @($tier1 + ($tier2 | Where-Object { $tier1 -notcontains $_ }) + ($tier3 | Where-Object { $tier1 -notcontains $_ -and $tier2 -notcontains $_ }))
        if ($sorted.Count -eq 0) { $sorted = @($all) }
        if ($sorted.Count -eq 0) {
            Write-Err2 "拿到的都是站点静态资源，不是视频地址（ID $id）"
            $failCount++
            continue
        }

        # 同一视频通常有 1080p/720p 多个变体：先 HEAD 问大小，按体积从大到小下（体积≈清晰度）
        try {
            $sized = @()
            $probeCount = 0
            foreach ($u in $sorted) {
                if ($probeCount -ge 8) { break }
                $probeCount++
                $sz = Get-UrlSize $u $ctx.Cookie
                $sized += [pscustomobject]@{ Url = $u; Size = $sz; Order = $probeCount }
            }
            if ($env:DOUYIN_DEBUG) { foreach ($s in $sized) { Write-Step ("  DEBUG 候选 size={0} {1}" -f $s.Size, $s.Url.Substring(0, [Math]::Min(160, $s.Url.Length))) } }
            if (@($sized | Where-Object { $_.Size -gt 0 }).Count -gt 0) {
                $sorted = @($sized | Sort-Object @{ Expression = { $_.Size }; Descending = $true }, @{ Expression = { $_.Order }; Descending = $false } | ForEach-Object { $_.Url })
                $top = $sized | Sort-Object Size -Descending | Select-Object -First 1
                Write-Step ("  按体积排好序，最大候选 {0:N1} MB" -f ($top.Size / 1MB))
            }
        } catch { }

        $base = Safe-FileName $ctx.Title ("douyin_" + $id)
        $dest = Unique-Path $OutDir $base '.mp4'
        $saved = $false

        # 抖音网页播放器把画面和声音拆成两条流：video 轨没音频，必须另抓 media-audio 轨再合并
        $audios = @($cands | Where-Object { $_ -match 'media-audio' -and $_ -notmatch 'douyinstatic\.com/(obj|aweme/static)' -and $_ -notmatch 'bytednsdoc\.com' } | Select-Object -Unique)
        $ffmpeg = Find-Ffmpeg
        $tmpV = Join-Path $env:TEMP ('dy_v_' + [guid]::NewGuid().ToString('N') + '.mp4')
        $tmpA = Join-Path $env:TEMP ('dy_a_' + [guid]::NewGuid().ToString('N') + '.m4a')
        $vidOk = $false
        foreach ($u in $sorted) {
            Write-Step ("  试着下画面: " + $u.Substring(0, [Math]::Min(110, $u.Length)))
            if (Save-Url $u $tmpV $ctx.Cookie) { $vidOk = $true; break }
        }
        if ($vidOk) {
            $audOk = $false
            if ($audios.Count -gt 0 -and $ffmpeg) {
                foreach ($a in $audios) {
                    Write-Step ("  试着下声音: " + $a.Substring(0, [Math]::Min(110, $a.Length)))
                    if (Save-Url $a $tmpA $ctx.Cookie) { $audOk = $true; break }
                }
            }
            if ($audOk) {
                Write-Step '  合并画面与声音…'
                if (Merge-Av $tmpV $tmpA $dest $ffmpeg) {
                    $saved = $true
                    Write-Ok '  （已合并音轨）'
                } else {
                    Write-Warn2 '  合并失败，保留无声画面'
                }
            } elseif ($audios.Count -gt 0 -and -not $ffmpeg) {
                Write-Warn2 '  找到音轨但没有 ffmpeg.exe，只能保存无声画面（把 ffmpeg.exe 放到工具包根目录即可）'
            } else {
                Write-Warn2 '  这条视频没抓到独立音轨，可能本身就是无声视频'
            }
            if (-not $saved) {
                Move-Item -LiteralPath $tmpV -Destination $dest -Force
                $saved = $true
            }
        }
        Remove-Item $tmpV,$tmpA -Force -ErrorAction SilentlyContinue
        if ($saved) {
            $mb = [Math]::Round((Get-Item $dest).Length / 1MB, 1)
            Write-Ok ("已保存: {0} ({1} MB)" -f $dest, $mb)
            $okCount++
        } else {
            if (Test-Path $dest) { Remove-Item $dest -Force -ErrorAction SilentlyContinue }
            Write-Err2 "所有候选地址都下不动（ID $id）"
            $failCount++
        }
    } catch {
        $ex = $_.Exception
        $msgs = @()
        while ($ex) {
            if ($ex.Message) { $msgs += $ex.GetType().Name + ': ' + $ex.Message }
            $ex = $ex.InnerException
        }
        if ($msgs.Count -eq 0) { $msgs = @($_.ToString()) }
        Write-Err2 ("出错: " + ($msgs -join ' <- '))
        if ($env:DOUYIN_DEBUG) { Write-Err2 ("位置: " + $_.InvocationInfo.PositionMessage) }
        $failCount++
    } finally {
        if ($ctx -and $ctx.Proc) { Stop-Browser $ctx.Proc }
    }
}

Write-Host ''
if ($okCount -gt 0) {
    Write-Ok "完成：成功 $okCount 个，失败 $failCount 个 → $OutDir"
} else {
    Write-Err2 "全部失败（$failCount 个）。把上面的 [X] 那几行发给我。"
}
if ($failCount -gt 0 -and $okCount -eq 0) { exit 2 }
exit 0

