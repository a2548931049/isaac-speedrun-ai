@echo off
setlocal
call "%~dp0Run-OfflineTests.cmd" audit %*
set "RESULT=%ERRORLEVEL%"
if "%~1"=="" pause
exit /b %RESULT%
