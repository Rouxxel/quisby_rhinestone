@echo off
REM Quisby-Rhinestone API - local development startup (Windows)
setlocal
cd /d "%~dp0"

python --version >nul 2>&1
if errorlevel 1 (
    echo Python 3.12+ is required.
    exit /b 1
)

if not exist ".venv" (
    echo Creating virtual environment in .venv
    python -m venv .venv
)

call .venv\Scripts\activate.bat
python -m pip install --quiet -r requirements-dev.txt
if errorlevel 1 exit /b 1

if not exist ".env" (
    copy .env.example .env >nul
    echo Created .env from .env.example
)

REM main.py loads .env and the centralized JSON configuration
python main.py
