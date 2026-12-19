@echo off
setlocal
pushd "%~dp0"
set "PYTHONUTF8=1"
set "PYTHON=python"
if exist ".offline\venv\Scripts\python.exe" set "PYTHON=.offline\venv\Scripts\python.exe"
if not "%~1"=="" goto files
for /f "delims=" %%i in ('powershell.exe -NoProfile -Command "[Environment]::GetFolderPath('MyDocuments')"') do set "DOCS=%%i"
"%PYTHON%" -B tools\arena.py report "%DOCS%\My Games\Binding of Isaac Repentance\log.txt" --open
goto end
:files
"%PYTHON%" -B tools\arena.py report %* --open
:end
set "RESULT=%ERRORLEVEL%"
if not "%RESULT%"=="0" pause
popd
exit /b %RESULT%
