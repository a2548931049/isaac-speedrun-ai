@echo off
setlocal
pushd "%~dp0"
if /i "%~1"=="audit" goto audit
if "%~1"=="" (
    call :values
) else (
    call Run-OfflineTests.cmd items %*
)
set "RESULT=%ERRORLEVEL%"
popd
if "%~1"=="" pause
exit /b %RESULT%

:audit
if not "%~2"=="" (
    echo Use Run-OfflineTests.cmd audit [base] [candidate] --suite lab for custom versions.
    popd
    exit /b 2
)
call :values
set "RESULT=%ERRORLEVEL%"
call Run-OfflineTests.cmd audit --suite lab --gate performance
if errorlevel 1 set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%

:values
    if exist ".offline\runs\full\" (
        call Run-OfflineTests.cmd items --logs ".offline\runs\full"
    ) else (
        call Run-OfflineTests.cmd items
    )
exit /b %ERRORLEVEL%
