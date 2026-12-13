@echo off
setlocal
pushd "%~dp0"
set "PYTHONDONTWRITEBYTECODE=1"
set "PYTHONUTF8=1"
if exist ".offline\venv\Scripts\python.exe" (
    ".offline\venv\Scripts\python.exe" -B tools\offline.py %*
) else (
    python -B tools\offline.py %*
)
set "TEST_RESULT=%ERRORLEVEL%"
popd
if "%~1"=="" pause
exit /b %TEST_RESULT%
