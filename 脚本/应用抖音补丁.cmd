@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"
echo ============================================
echo   给「视频下载器」加抖音下载
echo   参数： （无）=打补丁  -Force=重打  -Restore=撤销
echo   补丁文件都在 抖音补丁\ 文件夹里
echo ============================================
echo.
if not exist "%~dp0抖音补丁\抖音补丁.ps1" (
  echo [X] 找不到 %~dp0抖音补丁\抖音补丁.ps1
  echo     请把 抖音补丁 文件夹放回本目录再运行。
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0抖音补丁\抖音补丁.ps1" %*
echo.
pause
