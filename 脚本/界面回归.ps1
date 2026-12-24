$ErrorActionPreference='Stop'
$base=$PSScriptRoot
$testDir=Join-Path $base ('99_Build_Temp\ui-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($testDir)
$source=[IO.File]::ReadAllText("$base\视频下载器.ps1")
$core=[IO.File]::ReadAllText("$base\抖音补丁\抖音下载.ps1")
if ($core -match 'explorer\.exe') {throw '抖音任务自动打开目录'}
$ast=[Management.Automation.Language.Parser]::ParseInput($core,[ref]$null,[ref]$null)
$fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-VideoIds'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
$setup=$source.Substring(0,$source.IndexOf('[Windows.Forms.Application]::Run'))
$setup=$setup.Replace('$root = $PSScriptRoot','$root = $base').Replace("Join-Path `$configDir '保存目录","Join-Path `$testDir '保存目录").Replace("Join-Path `$configDir '网站Cookie","Join-Path `$testDir '网站Cookie").Replace("Join-Path `$configDir 'Cookie文件","Join-Path `$testDir 'Cookie文件")
$setup=$setup.Replace('$appRoot = Split-Path $root -Parent','$appRoot = $testDir')
. ([scriptblock]::Create($setup))
function Test-Components {return $true}
try {
    $form.Show()
    if ((Get-XhsLink '分享 http://xhslink.com/o/abc 打开') -ne 'https://xhslink.com/o/abc' -or (Get-XhsLink 'https://www.xiaohongshu.com.invalid/explore/abc')) {throw '小红书链接识别错误'}
    if ((Site-Key 'https://xhslink.com/a/123') -ne 'xiaohongshu.com') {throw '短链 Cookie 错误'}
    Add-DownloadLine 'XHS_IMAGES 2 4'
    if ($progressBar.Value -ne 500) {throw '图片进度错误'}
    if ($form.Text.Contains("海派小朋友Leo") -or $credit.Text -ne "作者：海派小朋友Leo" -or $credit.Font.SizeInPoints -ne 9 -or -not $credit.Visible -or $credit.Right -ne ($form.ClientSize.Width-30)) {throw "右上角署名不符合预览"}
    $loginError='ERROR: [vimeo] 123456: The web client only works when logged-in.'
    if ((Get-VimeoRetryUrl 'https://www.vimeo.com/123456?share=copy' $loginError) -ne 'https://vimeo.com/123456') {throw 'Vimeo 重试地址错误'}
    foreach ($other in 'https://vimeo.com.invalid/123456','https://vimeo.com/123456/private','https://player.vimeo.com/video/123456') {
        if (Get-VimeoRetryUrl $other $loginError) {throw 'Vimeo 误重试'}
    }
    if (Get-VimeoRetryUrl 'https://vimeo.com/123456' 'ERROR: disk full') {throw '本地错误触发重试'}
    $jar=Join-Path $testDir 'Cookies'
    [void][IO.Directory]::CreateDirectory($jar)
    $sample="# Netscape HTTP Cookie File`n#HttpOnly_.example.test`tTRUE`t/`tTRUE`t0`ttest`tfake"
    [IO.File]::WriteAllText("$jar\任意名称.txt",$sample)
    $urlBox.Text='https://player.example.test/watch'
    if ($script:cookieFile -ne "$jar\任意名称.txt") {throw '目录匹配失败'}
    $argsText=Download-Arguments $urlBox.Text $testDir $browserBox.SelectedItem $script:cookieFile
    if (!$argsText.Contains('--cookies '+(Quote-Argument $script:cookieFile))) {throw '未传入下载引擎'}
    [IO.File]::WriteAllText("$jar\任意名称.txt",$sample.Replace('.example.test','www.example.test').Replace('TRUE','FALSE'))
    $urlBox.Text='https://example.test/'
    if ($script:cookieFile) {throw '仅限 www 的记录不能用于主域名'}
    $urlBox.Text='https://www.example.test/'
    if (!$script:cookieFile) {throw '精确域名未匹配'}
    [IO.File]::WriteAllText("$jar\任意名称.txt",$sample)
    $urlBox.Text='https://player.example.test/watch'
    $script:siteCookies['player.example.test']="$testDir\missing.txt"
    [IO.File]::WriteAllText("$jar\new.txt",$sample)
    [IO.File]::SetLastWriteTimeUtc("$jar\任意名称.txt",[DateTime]::UtcNow.AddHours(-1))
    [IO.File]::WriteAllText("$jar\invalid.txt","invalid`n$sample")
    Match-SiteCookie
    if ($script:cookieFile -ne "$jar\new.txt") {throw '旧路径回退或新文件匹配失败'}
    $script:siteCookies['player.example.test']="$jar\任意名称.txt"
    Match-SiteCookie
    if ($script:cookieFile -ne "$jar\任意名称.txt") {throw '手动选择优先级错误'}
    $browserBox.SelectedIndex=0
    if ($script:cookieFile) {throw '关闭登录仍匹配'}
    $browserBox.SelectedIndex=2
    $urlBox.Text='https://fakeexample.test/'
    if ($script:cookieFile) {throw '跨域误匹配'}
    $project='https://www.behance.net/gallery/214876019/ARTE-A-Knitted-Christmas'
    $urlBox.Text=$project
    $urlBox.Select(5,0)
    $keys=[Windows.Forms.Keys]
    $event=New-Object Windows.Forms.KeyEventArgs ($keys::Control -bor $keys::A)
    $keyDown=$urlBox.GetType().GetMethod('OnKeyDown',[Reflection.BindingFlags]'Instance,NonPublic')
    [void]$keyDown.Invoke($urlBox,@($event.PSObject.BaseObject))
    if ($urlBox.SelectedText -cne $project -or !$event.SuppressKeyPress) {throw 'Ctrl+A 未全选链接'}
    $urlBox.SelectedText=''
    if ($urlBox.Text) {throw '删除后仍有残留'}
    $urlBox.Paste('https://example.org/new')
    if ($urlBox.Text -cne 'https://example.org/new') {throw '替换链接失败'}
    if ((Get-BehanceProject "$project`?tracking=1") -ne $project) {throw '作品地址识别失败'}
    foreach ($other in 'https://behance.net.invalid/gallery/123','https://www.behance.net/user','https://example.org/gallery/123') {
        if (Get-BehanceProject $other) {throw '非作品页被误识别'}
    }
    if (!$toggleLog -or $log.Visible -or !$paste) {throw '缺少粘贴或日志初始状态错误'}
    $toggleLog.PerformClick()
    if (!$log.Visible -or !$saveLog.Visible -or !$copyLog.Visible) {throw '日志未展开'}
    $toggleLog.PerformClick()
    $rng=New-Object Random 42
    foreach($i in 1..100){
        $id='77'+$rng.Next(10000000,99999999).ToString()+'123456789'
        $share="https://www.douyin.com/jingxuan/search/test?modal_id=$id&type=general"
        $direct="https://www.douyin.com/video/$id"
        if (!(Test-DouyinUrl $share) -or ((Get-VideoIds "$share $direct") -join ',') -ne $id) {throw '分享链接或去重失败'}
        $url="https://www.site$i.test/watch?a=$id&b=中文"
        if ((Site-Key $url) -ne "site$i.test" -or !(Download-Arguments $url $testDir).EndsWith((Quote-Argument $url))) {throw '链接失真'}
        if (Test-DouyinUrl "https://notdouyin.com/video/$id") {throw '相似域名被误判'}
        if (!(Test-DouyinUrl "复制 https://v.douyin.com/a$i/ 抖音")) {throw '短链未识别'}
        $batch=New-Object Text.StringBuilder
        Add-DownloadLine "[OK] 已保存: $testDir\中文 $id.mp4 ($i MB)"
        if ($script:resultPath -ne "$testDir\中文 $id.mp4") {throw '结果路径丢失'}
        $fixture=Join-Path $testDir 'fixture.txt'
        [IO.File]::WriteAllText($fixture,"# Netscape HTTP Cookie File`n#HttpOnly_.site$i.test`tTRUE`t/`tTRUE`t0`ttest`tfake")
        Assert-CookieSite $fixture "sub.site$i.test"
        $blocked=$false
        try {Assert-CookieSite $fixture "fakesite$i.test"} catch {$blocked=$true}
        if (!$blocked) {throw '跨站匹配'}
        Set-DyUiState ($i%2 -eq 0)
        if ($start.Enabled -eq $cancel.Enabled -or $paste.Enabled -ne $start.Enabled) {throw '运行状态错误'}
    }
    Set-DyUiState $false
    foreach ($mode in 0,1,2) {
        $browserBox.SelectedIndex=$mode
        foreach ($busy in $true,$false) {
            Set-DyUiState $busy
            if ($cookieButton.Enabled -ne (!$busy -and $mode -eq 2) -or $cancel.Visible -ne $busy -or $start.Visible -eq $busy) {throw '登录或操作按钮状态错误'}
        }
    }
    foreach ($ok in $false,$true) {
        foreach ($stopped in $false,$true) {
            $script:resultPath=$null
            Show-DownloadResult $ok $stopped
            if (($resultName.Text -eq '下载完成') -ne ($ok -and !$stopped)) {throw '完成状态错误'}
        }
    }
    $urlBox.Text='https://www.example.com/video/123'
    $folderBox.Text=$testDir
    $batch=New-Object Text.StringBuilder
    Add-DownloadLine "[OK] 已保存: $testDir\sample.mp4 (2.1 MB)"
    if ($script:resultPath -ne "$testDir\sample.mp4") {throw '抖音结果路径'}
    Add-DownloadLine "FINAL_FILE=$testDir\sample.mp4"
    if ($script:resultPath -ne "$testDir\sample.mp4") {throw '普通结果路径'}
    Set-DyUiState $true
    Add-DownloadLine '[download]  37.5% of 20MiB at 2MiB/s ETA 00:06'
    if (!$progressBar.Visible -or $progressBar.Value -ne 375) {throw '普通下载进度'}
    Add-DownloadLine '[*]   试着下声音: test'
    Add-DownloadLine 'DY_BYTES 128 512'
    if ($progressBar.Value -ne 250 -or $resultName.Text -notmatch '音频') {throw '音频进度'}
    Add-DownloadLine 'DY_BYTES 300 0'
    if ($progressBar.Style -ne 'Marquee') {throw '未知大小显示'}
    $script:lastActivity=[DateTime]::UtcNow.AddSeconds(-21)
    Refresh-DownloadAge
    if ($status.Text -notmatch '未收到') {throw '等待提示'}
    Add-DownloadLine '[*]   合并画面与声音…'
    if ($resultName.Text -notmatch '合并' -or $status.Text -match '未收到') {throw '阶段切换'}
    Set-DyUiState $false
    if ($progressBar.Visible -or $activityTimer.Enabled) {throw '结束未清理'}
    '100 generated cases + progress OK'
} finally {
    $form.Dispose()
    $timer.Dispose()
    foreach ($name in '任意名称.txt','new.txt','invalid.txt') {[IO.File]::Delete("$testDir\Cookies\$name")}
    foreach ($name in 'Cookies','配置') {
        if ([IO.Directory]::Exists("$testDir\$name")) {[IO.Directory]::Delete("$testDir\$name")}
    }
    foreach($file in 'fixture.txt','网站Cookie路径.json'){
        [IO.File]::Delete((Join-Path $testDir $file))
    }
    [IO.Directory]::Delete($testDir)
}


