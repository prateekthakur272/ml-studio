@echo off
rem The runtime's only entry point (Windows).
set "ROOT=%~dp0.."
if not defined ML_STUDIO_PYTHON set "ML_STUDIO_PYTHON=%ROOT%\.venv\Scripts\python.exe"
"%ML_STUDIO_PYTHON%" -I -u "%ROOT%\run_service.py" %*
