# VideoDownloader

Windows x64 便携视频下载器，支持 yt-dlp、抖音和 Behance 公开作品。请仅下载有权保存的内容。

## 使用

1. 从 [最新正式版](https://github.com/xia-laoshi-ai/VideoDownloader/releases/latest/download/VideoDownloader.zip) 下载 VideoDownloader.zip，完整解压到可写目录。
2. 双击根目录的 yt-dlp.exe（图形启动器）。首次启动联网从 [yt-dlp](https://github.com/yt-dlp/yt-dlp/releases) 和 [FFmpeg Builds](https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases) 下载 Windows 组件并校验 SHA-256。看到“组件已就绪”即可使用。失败时检查 GitHub 网络连接，再点开始下载重试。
3. 粘贴链接，选择保存目录，点开始下载。抖音和 Behance 使用 Chrome 或 Edge，Behance 还需要 PATH 中可运行的 Node.js 22 或更新版本。浏览器要求验证时，请在浏览器中完成。

## 更新

- **升级软件** 从本仓库最新正式 Release 获取清单和 ZIP，校验后替换界面和下载脚本。完成后重新打开。启动器有变动时需重新解压完整包。
- **检查引擎** 和 **升级 yt-dlp** 单独管理上游引擎。
- 请勿分享本地配置、浏览器登录文件或含私人链接的日志。

## 构建

在 Windows PowerShell 5.1 中运行 `./打包.ps1`，需要 .NET Framework 4.x C# 编译器。输出位于 dist。发布前修改脚本/version.txt 中的三段版本号，标签使用 v 加版本号，同时上传 VideoDownloader.zip 与 update.json。
