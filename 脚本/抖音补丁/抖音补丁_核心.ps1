# 抖音补丁_核心.ps1  ——  给「视频下载器」加抖音支持
# 由 应用抖音补丁.cmd 注入到 视频下载器.ps1，只加一个分支，不改原有任何下载逻辑。
# 原程序升级后重跑一次 应用抖音补丁.cmd 即可再打上。
#
# 工作方式：把 抖音下载.ps1 当子进程跑，输出流进原程序同一个日志框；
#          进度/完成状态也写回原来的 $status 标签。

$script:DyCoreScript = Join-Path $PSScriptRoot '抖音下载.ps1'
$script:DyProc = $null
$script:DyTimer = $null
$script:DyHooked = $false
$script:DyOutTask = $null
$script:DyErrTask = $null
$script:DyCancelled = $false
$script:DyProfileBase = $env:LOCALAPPDATA; if (-not $script:DyProfileBase) { $script:DyProfileBase = $env:TEMP }
$script:DyChromeProfile = Join-Path $script:DyProfileBase 'DouyinDownloadPatch\profile'

function Test-DouyinUrl([string]$text) {
    if (-not $text) { return $false }
    $t = $text.Trim()
    if ($t -match '(?i)(?<![a-z0-9_.-])(?:[a-z0-9-]+\.)*(?:ies)?douyin\.com(?=[:/?#\s]|$)') { return $true }
    if ($t -match '抖音' -and $t -match '\d{15,25}') { return $true }
    return $false
}

function Stop-DouyinDownload {
    if ($null -ne $script:DyProc -and -not $script:DyProc.HasExited) {
        & "$env:SystemRoot\System32\taskkill.exe" /PID $script:DyProc.Id /T /F 2>&1 | Out-Null
    }
    # 只收掉为抖音开的那只浏览器（按 --user-data-dir 路径认，不碰用户自己开的窗口）
    try {
        $profileArg = $script:DyChromeProfile
        Get-CimInstance Win32_Process -Filter "Name='chrome.exe' or Name='msedge.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -and $_.CommandLine.Contains($profileArg) } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    } catch { }
}

function Set-DyUiState([bool]$running) {
    try {
        $start.Enabled = -not $running
        $cancel.Enabled = $running
        $browse.Enabled = -not $running
        $folderBox.Enabled = -not $running
        $urlBox.Enabled = -not $running
        $browserBox.Enabled = -not $running
        $cookieButton.Enabled = ((-not $running) -and ($browserBox.SelectedIndex -eq 2))
        $update.Enabled = -not $running
        $checkUpdate.Enabled = -not $running
    } catch { }
}

function Step-DyDownload {
    $batch=New-Object Text.StringBuilder
    foreach ($kind in @('DyOutTask', 'DyErrTask')) {
        $task = Get-Variable -Name $kind -Scope Script -ValueOnly
        $count = 0
        while ($null -ne $task -and $task.IsCompleted -and $count -lt 100) {
            $line = $task.GetAwaiter().GetResult()
            if ($null -eq $line) { $task = $null; break }
            if ($line) {
                Add-DownloadLine $line
                if ($line -match '^\[OK\] 已保存') { $status.Text = '抖音：下载完成，正在收尾…' }
                elseif ($line -match '^\[X\]') { $status.Text = '抖音：下载失败（见下方日志）' }
            }
            if ($kind -eq 'DyOutTask') { $task = $script:DyProc.StandardOutput.ReadLineAsync() }
            else { $task = $script:DyProc.StandardError.ReadLineAsync() }
            $count++
        }
        Set-Variable -Name $kind -Scope Script -Value $task
    }

    if ($batch.Length) {$log.AppendText($batch.ToString())}
    if ($null -ne $script:DyProc -and $script:DyProc.HasExited -and $null -eq $script:DyOutTask -and $null -eq $script:DyErrTask) {
        $script:DyTimer.Stop()
        $code = 0
        try { $code = $script:DyProc.ExitCode } catch { }
        try { $script:DyProc.Dispose() } catch { }
        $script:DyProc = $null
        Set-DyUiState $false
        if ($script:DyCancelled) { $status.Text = '已取消抖音下载。' }
        elseif ($code -eq 0) { $status.Text = '抖音下载完成，可以打开保存文件夹。' }
        else { $status.Text = '抖音下载失败，请查看下方日志中的 [X] 提示。' }
        Show-DownloadResult ($code -eq 0) $script:DyCancelled
        $script:DyCancelled = $false
    }
}

function Invoke-DouyinBranch {
    if (-not (Test-DouyinUrl $urlBox.Text)) { return $false }

    if (-not $script:DyHooked) {
        $cancel.Add_Click({
            if ($script:DyProc) {
                $script:DyCancelled = $true
                Stop-DouyinDownload
            }
        })
        $form.Add_FormClosing({
            Stop-DouyinDownload
            if ($script:DyTimer) { $script:DyTimer.Stop() }
        })
        $script:DyTimer = New-Object Windows.Forms.Timer
        $script:DyTimer.Interval = 150
        $script:DyTimer.Add_Tick({ Step-DyDownload })
        $script:DyHooked = $true
    }

    if ($null -ne $script:DyProc) { return $true }   # 正在跑，忽略重复点击

    try {
        if (-not (Test-Path -LiteralPath $script:DyCoreScript -PathType Leaf)) {
            throw ("缺少 抖音下载.ps1（应与本文件放在同一目录：" + $PSScriptRoot + "）")
        }
        $dir = $folderBox.Text.Trim()
        if (-not $dir) { throw '请先选择保存目录。' }
        if (-not [IO.Path]::IsPathRooted($dir)) { throw '请选择完整的保存目录。' }
        [IO.Directory]::CreateDirectory($dir) | Out-Null
        [IO.File]::WriteAllText($settings, $dir)

        $u = ($urlBox.Text.Trim()).Replace('"', '')
        $exe = Join-Path $PSHOME 'powershell.exe'
        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = $exe
        $esc = { param($s) "'" + $s.Replace("'", "''") + "'" }
        $cmd = '[Console]::OutputEncoding=[Text.Encoding]::UTF8; & ' + (& $esc $script:DyCoreScript) + ' ' + (& $esc $u) + ' -OutDir ' + (& $esc $dir) + '; exit $LASTEXITCODE'
        $info.Arguments = '-NoProfile -ExecutionPolicy Bypass -Command "' + $cmd + '"'
        $info.WorkingDirectory = $PSScriptRoot
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $info.StandardOutputEncoding = [Text.Encoding]::UTF8
        $info.StandardErrorEncoding = [Text.Encoding]::UTF8

        $script:DyCancelled = $false
        $script:DyProc = New-Object Diagnostics.Process
        $script:DyProc.StartInfo = $info
        $script:DyProc.Start() | Out-Null
        $script:DyOutTask = $script:DyProc.StandardOutput.ReadLineAsync()
        $script:DyErrTask = $script:DyProc.StandardError.ReadLineAsync()

        $log.Clear()
        $log.AppendText('抖音链接已识别：交给专用解析器（Chrome 打开页面取播放地址）' + [Environment]::NewLine)
        $status.Text = '正在解析抖音视频…'
        Set-DyUiState $true
        $script:DyTimer.Start()
        return $true
    } catch {
        $msg = $_.Exception.Message
        try { $log.AppendText('[X] 抖音下载启动失败：' + $msg + [Environment]::NewLine) } catch { }
        try { $status.Text = '抖音下载启动失败（见日志）' } catch { }
        if ($env:DOUYIN_DEBUG) { throw }
        [Windows.Forms.MessageBox]::Show($msg, '抖音下载')
        return $true
    }
}
