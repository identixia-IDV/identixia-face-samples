@echo off
cd /d "%~dp0"
if /I "%PROCESSOR_ARCHITECTURE%"=="ARM64" (set LIB=windows-arm64) else (set LIB=windows-x64)
set APP=bin\%LIB%\Identixia.exe
if not exist "%APP%" (
  where python >nul 2>nul
  if errorlevel 1 goto use_py
  python app.py %*
  goto :eof
)
set PATH=%~dp0sdk\deps\%LIB%;%~dp0sdk\lib\%LIB%;%PATH%
start "" "%APP%" %*
goto :eof
:use_py
py -3 app.py %*
