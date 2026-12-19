@echo off
setlocal
pushd "%~dp0"
set "PYTHONUTF8=1"
set "PYTHON=python"
if exist ".offline\venv\Scripts\python.exe" set "PYTHON=.offline\venv\Scripts\python.exe"
if not "%~1"=="" goto custom
"%PYTHON%" -B tools\combat_replay.py verify tests\fixtures\decisions-mkyn.ir2.gz --carry
if errorlevel 1 goto failed
"%PYTHON%" -B tools\replay_eval.py tests\fixtures\decisions-mkyn.ir2.gz --view --out .offline\results\replay
if errorlevel 1 goto failed
start "" ".offline\results\replay\index.html"
popd
exit /b 0
:custom
"%PYTHON%" -B tools\replay_eval.py %* --view --out .offline\results\replay
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%
:failed
set "RESULT=%ERRORLEVEL%"
pause
popd
exit /b %RESULT%
