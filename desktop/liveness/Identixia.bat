@echo off
cd /d "%~dp0"
if /I "%PROCESSOR_ARCHITECTURE%"=="ARM64" (set LIB=windows-arm64) else (set LIB=windows-x64)
set APP=bin\%LIB%\Identixia.exe
if not exist "%APP%" (
  echo This desktop product opens %APP%.
  exit /b 1
)
set PATH=%~dp0sdk\deps\%LIB%;%~dp0sdk\lib\%LIB%;%PATH%
start "" "%APP%" %*
