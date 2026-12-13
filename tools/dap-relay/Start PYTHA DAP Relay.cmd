@echo off
rem PYTHA DAP relay: lets a Claude session debug PYTHA Lua plugins on this PC through GitHub.
rem Close this window (or press Ctrl+C) to stop it. Nothing runs when this window is closed.
rem
rem Read-only by default. To let the session run Lua inside PYTHA (evaluate / change variables),
rem add  --allow-evaluate  to the end of the %PY% line below, for that session only.
cd /d "%~dp0"
set PY=python
where python >nul 2>nul || set PY=py -3
%PY% relay.py run --repo PatrickMitchellUI/pytha-dap-mailbox %*
pause
