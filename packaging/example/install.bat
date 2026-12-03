@echo off
setlocal EnableExtensions
cd /d "%~dp0"
call "%~dp0service.bat" install
exit /b %ERRORLEVEL%
