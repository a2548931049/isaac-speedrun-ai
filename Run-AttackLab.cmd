@echo off
setlocal
pushd "%~dp0"
call Run-OfflineTests.cmd attacks %*
set "RESULT=%ERRORLEVEL%"
if "%~1"=="" (
    if "%RESULT%"=="0" start "" ".offline\results\attacks\index.html"
    if not "%RESULT%"=="0" pause
)
popd
exit /b %RESULT%
