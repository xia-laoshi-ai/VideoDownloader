param([switch]$SelfTest)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$root = $PSScriptRoot
#>>>DOUYIN-BEGIN v1
. (Join-Path $root '抖音补丁\抖音补丁_核心.ps1')
#<<<DOUYIN-END v1
$appRoot = Split-Path $root -Parent
$engine = Join-Path $appRoot '下载引擎'
$configDir = Join-Path $appRoot '配置'
$exe = Join-Path $engine 'yt-dlp.exe'
$settings = Join-Path $configDir '保存目录.txt'
$cookieSettings = Join-Path $configDir 'Cookie文件路径.txt'
$siteCookieSettings = Join-Path $configDir '网站Cookie路径.json'
function Get-VimeoRetryUrl([string]$url,[string]$message) {
    if ($message -notmatch '(?im)^ERROR: \[vimeo\].*(only works when logged-in|HTTP Error 403|verify you are human)') {return}
    if ($url.Trim() -match '^https?://(?:www\.)?vimeo\.com/(\d+)/?(?:[?#].*)?$') {
        return 'https://vimeo.com/'+$Matches[1]
    }
}
function Get-BehanceProject([string]$url) {
    if ($url.Trim() -match '^https?://(?:www\.)?behance\.net/gallery/(\d+(?:/[^?#\s"]*)?)(?:[?#].*)?$') {
        return 'https://www.behance.net/gallery/'+$Matches[1]
    }
}
function Get-XhsLink([string]$text) {
    if ($text -match '(?i)(?:^|\s)(https?://(?:(?:www\.)?xhslink\.com/|(?:www\.|m\.)?xiaohongshu\.com/(?:explore/|discovery/item/|user/profile/[\da-f]+/))[^\s"<>，。]+)') {
        return ($Matches[1] -replace '^http:', 'https:')
    }
}
function Cookie-Domain([string]$url) {
    if (Get-XhsLink $url) {return 'www.xiaohongshu.com'}
    return ([uri]$url).DnsSafeHost.ToLowerInvariant()
}
function Site-Key([string]$url) {
    if (Get-XhsLink $url) {return 'xiaohongshu.com'}
    $siteUri=$null
    if ([Uri]::TryCreate($url,[UriKind]::Absolute,[ref]$siteUri) -and $siteUri.Scheme -in @('http','https')) {
        return ($siteUri.DnsSafeHost.ToLowerInvariant() -replace '^www\.','')
    }
    return ''
}
function Quote-Argument([string]$value) {
    if ($value.Contains('"')) { throw '输入不能包含双引号。' }
    if ($value.EndsWith('\')) { $value += '.' }; return '"' + $value + '"'
}
function Assert-CookieSite([string]$cookieFile, [string]$site) {
    $matched=$false
    foreach ($line in [IO.File]::ReadAllLines($cookieFile)) {
        if ($line.StartsWith('#HttpOnly_')) { $line=$line.Substring(10) }
        elseif ($line.StartsWith('#')) { continue }
        $fields=$line.Split([char]9)
        if ($fields.Count -ne 7) { continue }
        $domain=$fields[0].TrimStart('.').ToLowerInvariant()
        if (!$domain.Contains('.') -or $fields[1] -notin 'TRUE','FALSE') {continue}
        if ($site -eq $domain -or ($fields[1] -eq 'TRUE' -and $site.EndsWith('.'+$domain))) { $matched=$true; break }
    }
    if (!$matched) { throw "Cookie文件没有适用于 $site 的记录，请从当前网站重新导出。未保存此选择。" }
}
function Login-Arguments([string]$browser, [string]$cookieFile) {
    switch ($browser) {
        'Edge' { return ' --cookies-from-browser edge' }
        'Cookie 文件（自动匹配）' {
            if (!(Test-Path -LiteralPath $cookieFile -PathType Leaf)) { throw '请选择 Netscape 格式的 Cookie 文件。' }
            $reader = [IO.File]::OpenText($cookieFile)
            try { $header = $reader.ReadLine() } finally { $reader.Dispose() }
            if ($header -notmatch '^# (Netscape HTTP Cookie File|HTTP Cookie File)') { throw 'Cookie 文件格式不正确，需要 Netscape 格式文本文件。' }
            return ' --cookies ' + (Quote-Argument $cookieFile)
        }
        default { return '' }
    }
}
function Download-Arguments([string]$url, [string]$folder, [string]$browser, [string]$cookieFile) {
    $uri = $null
    if (![Uri]::TryCreate($url, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -notin @('http','https')) { throw '请粘贴完整的 http 或 https 视频链接。' }
    if (![IO.Path]::IsPathRooted($folder)) { throw '请选择完整的保存目录。' }
    if ($browser -eq 'Cookie 文件（自动匹配）') { Assert-CookieSite $cookieFile $uri.DnsSafeHost.ToLowerInvariant() }
    return '--no-playlist --no-simulate --print "after_move:FINAL_FILE=%(filepath)s" --progress --newline --no-color --ffmpeg-location ' + (Quote-Argument $engine) + ' -f "bv*+ba/b" --merge-output-format mp4 --remux-video mp4 --no-overwrites -o "%(title)s.%(ext)s" -P ' + (Quote-Argument $folder) + (Login-Arguments $browser $cookieFile) + ' -- ' + (Quote-Argument $url)
}
if ($SelfTest) {
    $domainFixture=[IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($domainFixture,"# Netscape HTTP Cookie File`r`n#HttpOnly_.vimeo.com`tTRUE`t/`tTRUE`t0`tsession`tfake`r`n")
        Assert-CookieSite $domainFixture 'vimeo.com'
        Assert-CookieSite $domainFixture 'player.vimeo.com'
        foreach ($wrong in @('behance.net','fakevimeo.com','vimeo.com.evil.test')) {
            $blocked=$false
            try { Assert-CookieSite $domainFixture $wrong } catch { $blocked=$true }
            if (!$blocked) { throw 'Cookie域名隔离测试失败' }
        }
    } finally { [IO.File]::Delete($domainFixture) }
    if ((Login-Arguments 'Edge' '') -ne ' --cookies-from-browser edge') { throw 'Edge参数测试失败' }
    if ((Login-Arguments '不使用' '') -ne '') { throw '无登录参数测试失败' }
    $missingRejected=$false
    try { Login-Arguments 'Cookie 文件（自动匹配）' '' } catch { $missingRejected=$true }
    if (!$missingRejected) { throw '缺失Cookie验证失败' }
    $fixture=[IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($fixture,"# Netscape HTTP Cookie File`r`n")
        if (!(Login-Arguments 'Cookie 文件（自动匹配）' $fixture).Contains('--cookies "')) { throw 'Cookie参数测试失败' }
        [IO.File]::WriteAllText($fixture,'invalid')
        $invalidRejected=$false
        try { Login-Arguments 'Cookie 文件（自动匹配）' $fixture } catch { $invalidRejected=$true }
        if (!$invalidRejected) { throw 'Cookie格式验证失败' }
    } finally { [IO.File]::Delete($fixture) }
    $a = Download-Arguments 'https://example.com/watch?v=1&x=2' 'E:\test folder'
    if (!$a.Contains('"https://example.com/watch?v=1&x=2"')) { throw '参数引用测试失败' }
    $rejected = $false
    try { Download-Arguments 'file:///C:/test' 'E:\test' } catch { $rejected = $true }
    if (!$rejected) { throw '网址验证测试失败' }
    foreach ($name in @('yt-dlp.exe','ffmpeg.exe','ffprobe.exe')) { if (!(Test-Path -LiteralPath (Join-Path $engine $name))) { throw "缺少 $name" } }
    'SelfTest OK'; exit
}
$form = New-Object Windows.Forms.Form
$form.Text='视频下载器  v'+[IO.File]::ReadAllText("$root\version.txt").Trim()
$launcherPath=Join-Path $appRoot 'yt-dlp.exe'
[void][IO.Directory]::CreateDirectory($configDir)
if (Test-Path -LiteralPath $launcherPath -PathType Leaf) {$form.Icon=[Drawing.Icon]::ExtractAssociatedIcon($launcherPath)}
$form.Font=New-Object Drawing.Font('Microsoft YaHei UI',10)
$form.StartPosition='CenterScreen'
$form.BackColor='#F6F8FC'
$form.ForeColor='#161B26'
$form.ClientSize=New-Object Drawing.Size(760,492)
$form.MinimumSize=$form.Size
$form.AutoScaleMode='None'
function Add-ItemControl($type,$text,$x,$y,$width,$height,$anchor='Top, Left') {
    $c=New-Object "Windows.Forms.$type"
    $c.SetBounds($x,$y,$width,$height)
    $c.Anchor=$anchor
    $c.Text=$text
    $form.Controls.Add($c)
    if ($type -eq 'Label') {
        $c.TextAlign='MiddleLeft'
        $c.AutoEllipsis=$true
        $c.UseMnemonic=$false
    } elseif ($type -eq 'Button') {
        $c.FlatStyle='Flat'
        $c.FlatAppearance.BorderSize=0
        $c.BackColor='#E9EEF6'
        $c.Cursor='Hand'
        $c.Add_Resize({ Set-RoundedEdge $this })
        Set-RoundedEdge $c
    } elseif ($type -eq 'TextBox') {
        $c.BorderStyle='None'
        $c.BackColor='White'
    }
    return $c
}
function Set-RoundedEdge($control) {
    $path=New-Object Drawing.Drawing2D.GraphicsPath
    $w=$control.Width-16
    $h=$control.Height-16
    $path.AddArc(0,0,16,16,180,90)
    $path.AddArc($w,0,16,16,270,90)
    $path.AddArc($w,$h,16,16,0,90)
    $path.AddArc(0,$h,16,16,90,90)
    $path.CloseFigure()
    $control.Region=New-Object Drawing.Region($path)
    $path.Dispose()
}
$stretch='Top, Left, Right'
$right='Top, Right'
$credit=Add-ItemControl Label '作者：海派小朋友Leo' 490 20 240 26 $right
$credit.Font=New-Object Drawing.Font('Microsoft YaHei UI',9,[Drawing.FontStyle]::Regular,[Drawing.GraphicsUnit]::Point)
$credit.TextAlign='MiddleRight'
$credit.ForeColor='#69788D'
$credit.BringToFront()
$title=Add-ItemControl Label '视频或图文链接' 30 15 200 34
$title.Font=New-Object Drawing.Font('Microsoft YaHei UI',14,[Drawing.FontStyle]::Bold)
$form.Add_Paint({
    param($sender,$paint)
    foreach ($row in @(@(57,52),@(124,112))) {
        $x=$sender.ClientSize.Width-46
        $y=$row[0]
        $bottom=$y+$row[1]-16
        $path=New-Object Drawing.Drawing2D.GraphicsPath
        $path.AddArc(30,$y,16,16,180,90)
        $path.AddArc($x,$y,16,16,270,90)
        $path.AddArc($x,$bottom,16,16,0,90)
        $path.AddArc(30,$bottom,16,16,90,90)
        $path.CloseFigure()
        $paint.Graphics.SmoothingMode='AntiAlias'
        $paint.Graphics.FillPath([Drawing.Brushes]::White,$path)
        $paint.Graphics.DrawPath([Drawing.Pens]::Gainsboro,$path)
        $path.Dispose()
    }
})
$form.Add_Resize({$form.Invalidate(); if ($log -and $log.Visible) {$log.Height=[Math]::Max(40,$form.ClientSize.Height-508)}})
function Add-Symbol($code,$y) {
    $symbol=Add-ItemControl Label ([char]$code) 46 $y 32 32
    $symbol.Font=New-Object Drawing.Font('Segoe MDL2 Assets',14)
    $symbol.BackColor='White'
    $symbol.ForeColor='#1567DA'
    $symbol.BringToFront()
}
Add-Symbol 0xE71B 67
Add-Symbol 0xE8B7 136
Add-Symbol 0xE77B 192
$urlBox=Add-ItemControl TextBox '' 86 73 532 24 $stretch
$urlBox.Add_KeyDown({
    param($sender,$keyEvent)
    if ($keyEvent.KeyData -eq ([Windows.Forms.Keys]::Control -bor [Windows.Forms.Keys]::A)) {
        $sender.SelectAll()
        $keyEvent.SuppressKeyPress=$true
    }
})
$paste=Add-ItemControl Button '粘贴' 630 65 90 36 $right
$paste.Add_Click({if ([Windows.Forms.Clipboard]::ContainsText()) {$urlBox.Text=[Windows.Forms.Clipboard]::GetText().Trim(); $urlBox.Focus() | Out-Null}})
foreach ($row in @(@('保存位置',136),@('登录方式',192))) {
    $label=Add-ItemControl Label $row[0] 86 $row[1] 94 32
    $label.BackColor='White'
}
foreach ($y in 180,316,429) {
    $line=Add-ItemControl Panel '' 32 $y 696 1 $stretch
    $line.BackColor='#DCE2EA'
}
$folderBox=Add-ItemControl TextBox '' 190 142 420 24 $stretch
$folderBox.Text=Join-Path $appRoot 'downloads'
if (Test-Path -LiteralPath $settings) { $folderBox.Text=[IO.File]::ReadAllText($settings).Trim() }
$browse=Add-ItemControl Button '更改' 620 134 100 36 $right
$browserBox=Add-ItemControl ComboBox '' 190 194 270 30
$browserBox.DropDownStyle='DropDownList'
$browserBox.FlatStyle='Flat'
$browserBox.Items.AddRange(@('不使用','Edge','Cookie 文件（自动匹配）'))
$cookieButton=Add-ItemControl Button '选择文件' 620 190 100 36 $right
$script:cookieFile=''
$loginHint=Add-ItemControl Label '' 32 242 510 62 $stretch
$loginHint.ForeColor='#48566B'
$urlBox.AccessibleName='视频或图文链接'
$folderBox.AccessibleName='保存位置'
$browserBox.AccessibleName='登录方式'

$browserBox.Add_SelectedIndexChanged({
    $cookieButton.Enabled=($browserBox.SelectedIndex -eq 2)
    if ($browserBox.SelectedIndex -eq 1) { $loginHint.Text='Edge：若提示数据库占用，请完全退出Edge；解密失败可改用Cookie文件。' }
    elseif ($browserBox.SelectedIndex -eq 2) { $loginHint.Text='360：导出当前网站的Netscape格式Cookie后选择文件；不要分享或同步该文件。' }
    else { $loginHint.Text='不读取浏览器登录状态。' }
})
$browserBox.SelectedIndex=2
$script:siteCookies=@{}
if (Test-Path -LiteralPath $siteCookieSettings -PathType Leaf) {
    try {
        $loaded=[IO.File]::ReadAllText($siteCookieSettings) | ConvertFrom-Json
        foreach ($property in $loaded.PSObject.Properties) { $script:siteCookies[$property.Name]=[string]$property.Value }
    } catch { [Windows.Forms.MessageBox]::Show('网站Cookie路径配置无法读取，请重新选择文件。') }
}
if (!$script:siteCookies.ContainsKey('vimeo.com') -and (Test-Path -LiteralPath $cookieSettings -PathType Leaf)) {
    $savedCookiePath=[IO.File]::ReadAllText($cookieSettings).Trim()
    if (Test-Path -LiteralPath $savedCookiePath -PathType Leaf) {
        $script:siteCookies['vimeo.com']=$savedCookiePath
    }
}
$cookieDir=Join-Path $appRoot 'Cookies'
[void][IO.Directory]::CreateDirectory($cookieDir)
function Find-SiteCookie($key,$domain) {
    $saved=$script:siteCookies[$key]
    if ($saved -and [IO.File]::Exists($saved)) {
        try {
            [void](Login-Arguments 'Cookie 文件（自动匹配）' $saved)
            Assert-CookieSite $saved $domain
            return $saved
        } catch {}
    }
    $files=Get-ChildItem -LiteralPath $cookieDir -File -Filter '*.txt' -Attributes !ReparsePoint -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTimeUtc,Name -Descending
    foreach ($file in $files) {
        try {
            [void](Login-Arguments 'Cookie 文件（自动匹配）' $file.FullName)
            Assert-CookieSite $file.FullName $domain
            return $file.FullName
        } catch {continue}
    }
}
function Match-SiteCookie {
    $script:cookieFile=''
    if ($browserBox.SelectedIndex -ne 2) {return}
    $key=Site-Key $urlBox.Text.Trim()
    if (!$key) {
        $loginHint.Text='将 Netscape 格式的 .txt 文件放入 Cookies 文件夹，粘贴链接后自动匹配。'
        return
    }
    $domain=(Cookie-Domain $urlBox.Text.Trim())
    $script:cookieFile=Find-SiteCookie $key $domain
    if ($script:cookieFile) { $loginHint.Text=$key + ' · 已自动选择：' + [IO.Path]::GetFileName($script:cookieFile) }
    else { $loginHint.Text='未匹配到 Cookie，可直接下载或手动选择文件。' }
}
$urlBox.Add_TextChanged({ Match-SiteCookie })
$browserBox.Add_SelectedIndexChanged({ Match-SiteCookie })
Match-SiteCookie
$cookieButton.Add_Click({
    $dialog=New-Object Windows.Forms.OpenFileDialog; $dialog.Filter='Cookie文本文件 (*.txt)|*.txt|所有文件 (*.*)|*.*'
    try {
        $key=Site-Key $urlBox.Text.Trim()
        if (!$key) { throw '请先粘贴完整的视频链接，才能记住该网站对应的Cookie文件。' }
        if ($script:cookieFile -and (Test-Path -LiteralPath $script:cookieFile -PathType Leaf)) {
            $dialog.InitialDirectory=[IO.Path]::GetDirectoryName($script:cookieFile)
            $dialog.FileName=[IO.Path]::GetFileName($script:cookieFile)
        }
        if ($dialog.ShowDialog() -eq 'OK') {
            Login-Arguments 'Cookie 文件（自动匹配）' $dialog.FileName | Out-Null
            Assert-CookieSite $dialog.FileName (Cookie-Domain $urlBox.Text.Trim())
            $script:siteCookies[$key]=$dialog.FileName
            [IO.File]::WriteAllText($siteCookieSettings,($script:siteCookies | ConvertTo-Json))
            $script:cookieFile=$dialog.FileName
            Match-SiteCookie
        }
    } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'无法选择Cookie文件') }
    finally { $dialog.Dispose() }
})
$start=Add-ItemControl Button '↓  开始下载' 562 252 168 48 $right
$start.BackColor='#0562DB'
$start.ForeColor='White'
$start.Font=New-Object Drawing.Font('Microsoft YaHei UI',12,[Drawing.FontStyle]::Bold)
$cancel=Add-ItemControl Button '取消下载' 562 252 168 48 $right
$cancel.Enabled=$false
$cancel.Visible=$false
$start.Add_EnabledChanged({
    $paste.Enabled=$start.Enabled
    $start.Visible=$start.Enabled
    $cancel.Visible=!$start.Enabled
    if (!$start.Enabled) {
        $progressBar.Visible=$true
        $script:videoIndex=''
        Set-DownloadStage '正在解析链接'
        $activityTimer.Start()
        $preview.Visible=$false
        $script:resultPath=$null; $script:imageCount=0
        $script:resultFolder=$folderBox.Text.Trim()
    } else {
        $activityTimer.Stop()
        $progressBar.Visible=$false
    }
})
$preview=Add-ItemControl PictureBox '' 32 334 136 76
$preview.SizeMode='Zoom'
$preview.BackColor='#E5ECF8'
Set-RoundedEdge $preview
$preview.Visible=$false
$resultName=Add-ItemControl Label '准备就绪' 32 336 525 34 $stretch
$resultName.Font=New-Object Drawing.Font('Microsoft YaHei UI',12,[Drawing.FontStyle]::Bold)
$status=Add-ItemControl Label '视频默认 MP4 · 小红书图片保存为 JPG · 多图自动建文件夹' 32 370 525 40 $stretch
$status.ForeColor='#48566B'
$open=Add-ItemControl Button '打开文件夹' 585 352 145 40 $right
$toggleLog=Add-ItemControl Button '›  下载日志' 30 442 120 36
$appUpdate=Add-ItemControl Button '升级软件' 392 442 96 36 $right
$checkUpdate=Add-ItemControl Button '检查引擎' 490 442 110 36 $right
$update=Add-ItemControl Button '升级 yt-dlp' 610 442 120 36 $right
foreach ($item in $toggleLog,$checkUpdate,$update,$appUpdate) {$item.BackColor=$form.BackColor}
$checkUpdate.Add_EnabledChanged({$appUpdate.Enabled=$checkUpdate.Enabled})
$log=Add-ItemControl TextBox '' 32 496 696 150 'Top, Bottom, Left, Right'
$log.Multiline=$true
$log.ReadOnly=$true
$log.ScrollBars='Both'
$log.WordWrap=$false
$copyLog=Add-ItemControl Button '复制日志' 158 442 110 36
$saveLog=Add-ItemControl Button '导出日志…' 276 442 110 36
function Show-LogPanel([bool]$expanded) {
    $form.MinimumSize=New-Object Drawing.Size(776,538)
    $log.Visible=$copyLog.Visible=$saveLog.Visible=$expanded
    $toggleLog.Text=if ($expanded) {'⌄  下载日志'} else {'›  下载日志'}
    $height=if ($expanded) {650} else {492}
    if ($form.WindowState -eq 'Normal') {
        $form.Height=$height+$form.Height-$form.ClientSize.Height
        if ($expanded) {
            $area=[Windows.Forms.Screen]::FromControl($form).WorkingArea
            $form.Top=[Math]::Max($area.Top,[Math]::Min($form.Top,$area.Bottom-$form.Height))
        }
    }
    if ($expanded) {$form.MinimumSize=New-Object Drawing.Size(776,630)}
    $log.Height=[Math]::Max(40,$form.ClientSize.Height-508)
}
$toggleLog.Add_Click({Show-LogPanel (!$log.Visible)})
Show-LogPanel $false
function Show-DownloadResult([bool]$success,[bool]$cancelled) {
    $resultName.Text=if ($cancelled) {'已取消'} elseif ($success) {'下载完成'} else {'下载失败'}
    if (!$success -and !$cancelled) {Show-LogPanel $true}
    if (!$success -or $cancelled -or !$script:resultPath) {return}
    try {
        if (![IO.Path]::IsPathRooted($script:resultPath)) {return}
        $parent=[IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($script:resultPath))
        $baseDir=if ($script:imageCount -gt 1) {[IO.Path]::GetDirectoryName($parent)} else {$parent}
        if (!$baseDir -or $baseDir.TrimEnd('\') -ne [IO.Path]::GetFullPath($script:resultFolder).TrimEnd('\')) {return}
        $file=Get-Item -LiteralPath $script:resultPath -ErrorAction Stop
        $resultName.Text=$file.Name
        $status.Text='✓  下载完成 · {0:N1} MB' -f ($file.Length/1MB)
        $script:resultFolder=$file.DirectoryName
        $info=New-Object Diagnostics.ProcessStartInfo
        if ($script:imageCount) {$status.Text="✓  已保存 $script:imageCount 张图片"}
        $info.FileName=Join-Path $engine 'ffmpeg.exe'
        $info.Arguments='-nostdin -loglevel error -protocol_whitelist file -i '+(Quote-Argument $file.FullName)+' -frames:v 1 -vf scale=272:152:force_original_aspect_ratio=decrease -f image2pipe -vcodec mjpeg -'
        $info.UseShellExecute=$false
        $info.CreateNoWindow=$true
        $info.RedirectStandardOutput=$true
        $child=[Diagnostics.Process]::Start($info)
        $buffer=New-Object IO.MemoryStream
        try {
            $copy=$child.StandardOutput.BaseStream.CopyToAsync($buffer)
            if (!$child.WaitForExit(1200)) {$child.Kill(); return}
            if (!$copy.Wait(300) -or !$buffer.Length) {return}
            $buffer.Position=0
            $image=[Drawing.Image]::FromStream($buffer)
            if ($preview.Image) {$preview.Image.Dispose()}
            $preview.Image=New-Object Drawing.Bitmap($image)
            $image.Dispose()
            $preview.Visible=$true
        } finally {$child.Dispose(); $buffer.Dispose()}
    } catch {return}
}
$preview.Add_VisibleChanged({
    $left=if ($preview.Visible) {184} else {32}
    foreach ($item in $resultName,$status) {$item.Left=$left; $item.Width=$open.Left-$left-12}
})
$progressBar=Add-ItemControl ProgressBar '' 32 411 525 9 $stretch
$progressBar.Maximum=1000
$progressBar.Visible=$false
$activityTimer=New-Object Windows.Forms.Timer
$activityTimer.Interval=1000
function Refresh-DownloadAge {
    $age=[int]([DateTime]::UtcNow-$script:lastActivity).TotalSeconds
    if ($age -ge 20) {
        $progressBar.MarqueeAnimationSpeed=0
        $status.Text="$script:stageDetail · 已 $age 秒未收到新进度，可展开日志查看"
    } else {
        $status.Text="$script:stageDetail · 上次更新 $age 秒前"
    }
}
$activityTimer.Add_Tick({Refresh-DownloadAge})
$form.Add_FormClosed({$activityTimer.Dispose()})
function Set-DownloadStage($stage,$detail='处理中',[double]$percent=-1) {
    $stage=$script:videoIndex+$stage
    $script:lastActivity=[DateTime]::UtcNow
    $script:stageDetail=$detail
    if ($percent -ge 0) {
        $progressBar.Style='Continuous'
        $progressBar.Value=[Math]::Min(1000,[int]($percent*10))
        $resultName.Text=('{0} · {1:0.#}%' -f $stage,$percent)
    } else {
        $progressBar.Style='Marquee'
        $progressBar.MarqueeAnimationSpeed=30
        $resultName.Text=$stage
    }
    Refresh-DownloadAge
}
function Add-DownloadLine([string]$line) {
    if ($line -match '^XHS_IMAGES (\d+) ([1-9]\d*)$') {
        $script:imageCount=[int]$Matches[2]
        Set-DownloadStage "小红书图片 $($Matches[1]) / $script:imageCount" '按笔记顺序保存' (100.0*[int]$Matches[1]/$script:imageCount)
        return
    }
    if ($line -match '^DY_BYTES (\d+) (\d+)$') {
        $received=[long]$Matches[1]
        $size=[long]$Matches[2]
        $stage=if ($resultName.Text -match '音频') {'正在下载音频'} else {'正在下载视频'}
        $detail='已接收 {0:N1} MB' -f ($received/1MB)
        if ($size -gt 0) {Set-DownloadStage $stage $detail (100.0*$received/$size)}
        else {Set-DownloadStage $stage $detail}
        return
    }
    if ($activityTimer.Enabled) {
        switch -Regex ($line) {
            '^\[Behance\] 视频 (\d+ / \d+)' {
                $script:videoIndex=$Matches[1]+' · '
                Set-DownloadStage '正在获取视频信息'
                break
            }
            '^\[Behance\] 请在浏览器' {Set-DownloadStage '请查看浏览器窗口' '等待作品加载或验证'; break}
            '^\[Behance\] 正在加载' {Set-DownloadStage '正在加载 Behance 作品'; break}
            '^\[download\]\s+(\d+(?:\.\d+)?)%(.*)' {
                $detail=$Matches[2].Trim() -replace '^of\s+','总计 ' -replace '\s+at\s+',' · ' -replace ' ETA ',' · 剩余 '
                Set-DownloadStage '正在下载' $detail ([double]$Matches[1])
                break
            }
            '试着下声音' {Set-DownloadStage '正在下载音频'; break}
            '试着下画面|^\[download\] Destination' {Set-DownloadStage '正在下载视频'; break}
            '合并画面与声音|^\[Merger\]' {Set-DownloadStage '正在合并音视频'; break}
            '^\[(VideoRemuxer|Fixup\w*)\]|^\[OK\] 已保存|^FINAL_FILE=' {Set-DownloadStage '正在整理文件'; break}
            '验证码/登录框|已等 \d+ 秒' {Set-DownloadStage '等待浏览器确认' '请查看浏览器窗口'; break}
            '页面加载中|^\[\*\] 打开 |Downloading webpage' {Set-DownloadStage '正在加载视频页面'; break}
            '候选地址|Downloading .*JSON|Downloading .*manifest' {Set-DownloadStage '正在获取视频信息'; break}
            'Retrying|刷新一次再试' {Set-DownloadStage '正在重试'; break}
            '^\[download\].*?(\d+(?:\.\d+)?[KMG]?i?B)\s+at ' {Set-DownloadStage '正在下载' ("已接收 "+$Matches[1]); break}
        }
    }
    if ($line.StartsWith('FINAL_FILE=')) {$script:resultPath=$line.Substring(11); return}
    if ($line -match '^\[OK\] 已保存: (.+) \([0-9.,]+ MB\)') {$script:resultPath=$Matches[1]}
    [void]$batch.AppendLine($line)
}

$versionTimer=New-Object Windows.Forms.Timer
$versionTimer.Interval=200
function Start-VersionTask([bool]$install,[string]$taskName='更新引擎') {
    if ($versionTimer.Enabled -or !$start.Enabled) {return}
    $script:versionState=[hashtable]::Synchronized(@{Message='正在连接官方发布页…'})
    $script:versionJob=[PowerShell]::Create()
    try {
        $worker=Join-Path $root "$taskName.ps1"
        [void]$script:versionJob.AddCommand($worker).AddParameter('State',$script:versionState)
        if ($taskName -ne '升级软件') {[void]$script:versionJob.AddParameter('Exe',$exe)}
        if ($taskName -eq '更新引擎') {[void]$script:versionJob.AddParameter('Install',$install)}
        $script:versionTask=$script:versionJob.BeginInvoke()
        $checkUpdate.Enabled=$update.Enabled=$false
        $start.Visible=$false
        $status.Text=$script:versionState.Message
        $resultName.Text=if ($taskName -ne '更新引擎') {$taskName} elseif ($install) {'升级 yt-dlp'} else {'检查更新'}
        $preview.Visible=$false
        $versionTimer.Start()
    } catch {
        $script:versionJob.Dispose()
        $status.Text='无法启动更新任务，请检查脚本目录。'
    }
}
$versionTimer.Add_Tick({
    if (!$script:versionTask.IsCompleted) {
        $status.Text=$script:versionState.Message
        return
    }
    $versionTimer.Stop()
    try {
        $status.Text=($script:versionJob.EndInvoke($script:versionTask) -join ' ')
        if ($script:versionJob.HadErrors) {throw $script:versionJob.Streams.Error[0]}
    } catch {
        $reason=$_.Exception.GetBaseException().Message
        if ($reason -match '403|429|rate limit') {$reason='GitHub 暂时限制访问，请稍后重试。'}
        $status.Text="更新失败 · $reason"
        $log.AppendText($status.Text+[Environment]::NewLine)
        Show-LogPanel $true
    } finally {
        $script:versionJob.Dispose()
        $start.Visible=$checkUpdate.Enabled=$update.Enabled=$true
    }
})
$form.Add_FormClosing({
    param($sender,$eventArgs)
    if ($versionTimer.Enabled) {
        $eventArgs.Cancel=$true
        $resultName.Text='更新任务结束后即可关闭'
    }
})
$checkUpdate.Add_Click({Start-VersionTask $false})
$update.Add_Click({Start-VersionTask $true})
$appUpdate.Add_Click({Start-VersionTask $true '升级软件'})
function Test-Components {
    foreach ($name in 'yt-dlp.exe','ffmpeg.exe','ffprobe.exe') {
        if (![IO.File]::Exists("$engine\$name")) {return $false}
    }
    return $true
}
$copyLog.Add_Click({
    try {
        if (!$log.Text) { throw '当前没有日志，请先执行下载。' }
        [Windows.Forms.Clipboard]::SetText($status.Text + [Environment]::NewLine + $log.Text)
        [Windows.Forms.MessageBox]::Show('日志已复制，可以直接粘贴。分享前请检查私人链接和路径。','复制日志')
    } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'复制失败') }
})
$saveLog.Add_Click({
    $dialog=New-Object Windows.Forms.SaveFileDialog
    try {
        if (!$log.Text) { throw '当前没有日志，请先执行下载。' }
        $dialog.Filter='文本日志 (*.txt)|*.txt'; $dialog.FileName='下载日志-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt'
        if ($dialog.ShowDialog() -eq 'OK') {
            [IO.File]::WriteAllText($dialog.FileName,$status.Text + [Environment]::NewLine + $log.Text,(New-Object Text.UTF8Encoding($true)))
        }
    } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'导出失败') }
    finally { $dialog.Dispose() }
})
$script:process=$null; $script:cancelled=$false
$script:outTask=$null; $script:errTask=$null
$timer = New-Object Windows.Forms.Timer; $timer.Interval=150
$browse.Add_Click({
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    $dialog.SelectedPath=$folderBox.Text
    if ($dialog.ShowDialog() -eq 'OK') { $folderBox.Text=$dialog.SelectedPath }
    $dialog.Dispose()
})
$open.Add_Click({
    $openDir=if ($script:resultPath -and $script:resultFolder) {$script:resultFolder} else {$folderBox.Text}
    try { if (!(Test-Path -LiteralPath $openDir -PathType Container)) { throw '保存目录尚不存在。' }; Start-Process explorer.exe -ArgumentList (Quote-Argument $openDir) } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message) }
})
$start.Add_Click({
    try {
        #>>>DOUYIN-BEGIN v1
        if (Invoke-DouyinBranch) { return }
        #<<<DOUYIN-END v1
        if (!(Test-Components)) {Start-VersionTask $true '安装组件'; return}
        $project=Get-BehanceProject $urlBox.Text
        $program=$exe
        $xhs=Get-XhsLink $urlBox.Text
        if ($xhs) {
            Match-SiteCookie
            $project=$xhs
        }
        if ($project) {
            $program=(Get-Command node.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
            $folder=$folderBox.Text.Trim()
            if (![IO.Path]::IsPathRooted($folder)) {throw '请选择完整的保存目录。'}
            $arguments=(Quote-Argument (Join-Path $root 'Behance.mjs'))+' '+(Quote-Argument $project)+' '+(Quote-Argument $folder)
            if ($xhs) {
                if ($script:cookieFile) {$arguments+=' --cookies '+(Quote-Argument $script:cookieFile)}
                elseif ($browserBox.SelectedIndex -eq 1) {$arguments+=' --cookies-from-browser edge'}
            }
        } else {
            Match-SiteCookie
            $loginChoice=[string]$browserBox.SelectedItem
            if ($browserBox.SelectedIndex -eq 2 -and !$script:cookieFile) { $loginChoice='不使用' }
            $arguments = Download-Arguments $urlBox.Text.Trim() $folderBox.Text.Trim() $loginChoice $script:cookieFile
        #>>>DOUYIN-BEGIN v1
        $arguments = $arguments.Replace('--no-playlist ', '--encoding utf-8 --no-playlist ')
        #<<<DOUYIN-END v1
        }
        foreach ($name in @('yt-dlp.exe','ffmpeg.exe','ffprobe.exe')) { if (!(Test-Path -LiteralPath (Join-Path $engine $name))) { throw "缺少 $name" } }
        [IO.Directory]::CreateDirectory($folderBox.Text.Trim()) | Out-Null
        [IO.File]::WriteAllText($settings,$folderBox.Text.Trim())
        $info=New-Object Diagnostics.ProcessStartInfo
        $info.FileName=$program; $info.Arguments=$arguments; $info.WorkingDirectory=$engine
        $info.UseShellExecute=$false; $info.CreateNoWindow=$true
        $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
        $info.StandardOutputEncoding=[Text.Encoding]::UTF8; $info.StandardErrorEncoding=[Text.Encoding]::UTF8
        $info.EnvironmentVariables['PYTHONIOENCODING']='utf-8'
        Start-DownloadProcess $info
        $script:cancelled=$false; $log.Clear(); $status.Text='正在下载…'; $start.Enabled=$false; $cancel.Enabled=$true; $browse.Enabled=$false; $folderBox.Enabled=$false; $urlBox.Enabled=$false
        $timer.Start()
        $browserBox.Enabled=$false; $cookieButton.Enabled=$false
        $update.Enabled=$false
        $checkUpdate.Enabled=$false
    } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'无法开始下载') }
})
function Start-DownloadProcess($info) {
    $child=New-Object Diagnostics.Process
    $child.StartInfo=$info
    [void]$child.Start()
    if ($script:process) {$script:process.Dispose()}
    $script:process=$child
    $script:outTask=$child.StandardOutput.ReadLineAsync()
    $script:errTask=$child.StandardError.ReadLineAsync()
}
$timer.Add_Tick({
    $batch=New-Object Text.StringBuilder
    foreach ($kind in @('outTask','errTask')) {
        $task=Get-Variable -Name $kind -Scope Script -ValueOnly
        $count=0
        while ($null -ne $task -and $task.IsCompleted -and $count -lt 100) {
            $line=$task.GetAwaiter().GetResult()
            if ($null -eq $line) { $task=$null; break }
            Add-DownloadLine $line
            if ($kind -eq 'outTask') { $task=$script:process.StandardOutput.ReadLineAsync() } else { $task=$script:process.StandardError.ReadLineAsync() }
            $count++
        }
        Set-Variable -Name $kind -Scope Script -Value $task
    }
    if ($batch.Length) {$log.AppendText($batch.ToString())}
    if ($script:process.HasExited -and $null -eq $script:outTask -and $null -eq $script:errTask) {
        if (!$script:cancelled -and $script:process.ExitCode -ne 0 -and $script:process.StartInfo.FileName -eq $exe) {
            $retryUrl=Get-VimeoRetryUrl $urlBox.Text $log.Text
            if ($retryUrl) {
                try {
                    $retryInfo=New-Object Diagnostics.ProcessStartInfo
                    $retryInfo.FileName=(Get-Command node.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
                    $retryInfo.Arguments=(Quote-Argument (Join-Path $root 'Behance.mjs'))+' '+(Quote-Argument $retryUrl)+' '+(Quote-Argument $folderBox.Text.Trim())
                    $retryInfo.WorkingDirectory=$engine
                    $retryInfo.UseShellExecute=$false
                    $retryInfo.CreateNoWindow=$true
                    $retryInfo.RedirectStandardOutput=$retryInfo.RedirectStandardError=$true
                    $retryInfo.StandardOutputEncoding=$retryInfo.StandardErrorEncoding=[Text.Encoding]::UTF8
                    Start-DownloadProcess $retryInfo
                    Set-DownloadStage '正在加载 Vimeo 视频页面'
                    $log.AppendText("[Vimeo] 正在使用浏览器重试。"+[Environment]::NewLine)
                    return
                } catch {$log.AppendText("无法启动 Vimeo 浏览器模式，请检查 Node.js。"+[Environment]::NewLine)}
            }
        }
        $timer.Stop()
        if ($script:cancelled) { $status.Text='已取消；部分下载文件可能保留，可重试续传。' }
        elseif ($script:process.ExitCode -eq 0) { $status.Text='下载完成，可以打开保存文件夹。' }
        else { $status.Text='下载失败，请查看下方日志中的 ERROR 信息。' }
        Show-DownloadResult ($script:process.ExitCode -eq 0) $script:cancelled
        if ($script:videoIndex -and !$script:cancelled -and $script:process.ExitCode -eq 0) {
            $status.Text="✓  $($script:videoIndex)下载完成"
        }
        $script:process.Dispose(); $script:process=$null
        $start.Enabled=$true; $cancel.Enabled=$false; $browse.Enabled=$true; $folderBox.Enabled=$true; $urlBox.Enabled=$true
        $browserBox.Enabled=$true; $cookieButton.Enabled=($browserBox.SelectedIndex -eq 2)
        $update.Enabled=$true
        $checkUpdate.Enabled=$true
    }
})
function Stop-Download {
    if ($null -ne $script:process -and !$script:process.HasExited) {
        $script:cancelled=$true
        & "$env:SystemRoot\System32\taskkill.exe" /PID $script:process.Id /T /F 2>&1 | Out-Null
    }
}
$cancel.Add_Click({ Stop-Download })
$form.Add_FormClosing({ Stop-Download; $timer.Stop() })
$form.Add_Shown({
    $urlBox.Focus()
    if (!(Test-Components)) {Start-VersionTask $true '安装组件'}
})
[Windows.Forms.Application]::Run($form)
$timer.Dispose(); $form.Dispose()
