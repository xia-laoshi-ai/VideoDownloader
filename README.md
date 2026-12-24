# VideoDownloader

Windows x64 便携视频下载器，支持 yt-dlp、抖音和 Behance 公开作品。请仅下载有权保存的内容。

## 使用

1. 从 [最新正式版](https://github.com/xia-laoshi-ai/VideoDownloader/releases/latest/download/VideoDownloader.zip) 下载 VideoDownloader.zip，完整解压到可写目录。
2. 双击根目录的 yt-dlp.exe（图形启动器）。首次启动联网从 [yt-dlp](https://github.com/yt-dlp/yt-dlp/releases) 和 [FFmpeg Builds](https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases) 下载 Windows 组件并校验 SHA-256。看到“组件已就绪”即可使用。失败时检查 GitHub 网络连接，再点开始下载重试。
3. 粘贴链接，选择保存目录，点开始下载。Vimeo 公开作品直链遇到登录或验证类错误时会自动重试一次。抖音、小红书、Behance 和 Vimeo 重试在后台运行 Chrome 或 Edge，不弹出浏览器窗口。小红书、Behance 和 Vimeo 重试需要 Node.js 22 或更新版本。网站要求登录或验证时，下载可能失败，请自行在浏览器确认访问权限后重试。

## 自动匹配 Cookies

首次打开软件后，将浏览器导出的 Netscape 格式 .txt 文件放入软件根目录的 Cookies 文件夹。登录方式选「Cookie 文件（自动匹配）」，粘贴视频链接即可查看匹配结果。文件名可自定。有效的手动选择优先，找不到时按修改时间从新到旧匹配文件内的域名。移动软件后可直接携带 Cookies 文件夹。

此选项用于 yt-dlp 常规下载。抖音和 Behance 专用浏览器流程独立运行。匹配到域名不代表登录仍有效。请将 Cookies 保存在本机，避免提交或分享。

## 更新

- **升级软件** 从本仓库最新正式 Release 获取清单和 ZIP，校验后替换界面和下载脚本。完成后重新打开。启动器有变动时需重新解压完整包。
- **检查引擎** 和 **升级 yt-dlp** 单独管理上游引擎。
- 请勿分享本地配置、浏览器登录文件或含私人链接的日志。

## 构建

在 Windows PowerShell 5.1 中运行 `./打包.ps1`，需要 .NET Framework 4.x C# 编译器。输出位于 dist。发布前修改脚本/version.txt 中的三段版本号，标签使用 v 加版本号，同时上传 VideoDownloader.zip 与 update.json。
