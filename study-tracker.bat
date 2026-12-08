
@echo off
setlocal EnableExtensions

:: ==================================================
:: Configuration
:: ==================================================

set "SCRIPT_DIR=%~dp0"
set "REMOTE_NAME=origin"
set "BRANCH_NAME=main"

:: Data repo: the study-tracker-data folder next to this one (set DATA_REPO to override)
if not defined DATA_REPO set "DATA_REPO=%SCRIPT_DIR%..\study-tracker-data"
for %%i in ("%DATA_REPO%") do set "DATA_REPO=%%~fi"

:: Remove trailing backslash
if "%DATA_REPO:~-1%"=="\" set "DATA_REPO=%DATA_REPO:~0,-1%"

if not exist "%DATA_REPO%\" (
    echo Error: data folder not found: %DATA_REPO%
    echo Clone study-tracker-data next to this folder, or set DATA_REPO.
    pause
    exit /b 1
)

:: ==================================================
:: Check Git repository
:: ==================================================

if not exist "%DATA_REPO%\.git" (
    echo Note: %DATA_REPO% is not a Git repository.
    echo Skipping GitHub synchronisation.
    goto START_APP
)

:: ==================================================
:: Pull latest data
:: ==================================================

echo.
echo Pulling latest data from GitHub...

git -C "%DATA_REPO%" pull --rebase --autostash "%REMOTE_NAME%" "%BRANCH_NAME%"

if errorlevel 1 (
    echo Warning: Git pull failed. Continuing with local data.
)

:: ==================================================
:: Launch application
:: ==================================================

:START_APP

echo.
echo Starting Study Tracker...

cd /d "%SCRIPT_DIR%"

python app.py --data-dir "%DATA_REPO%"

set "APP_STATUS=%ERRORLEVEL%"

:: ==================================================
:: Push latest data
:: ==================================================

if not exist "%DATA_REPO%\.git" goto END

echo.
echo Syncing data to GitHub...

git -C "%DATA_REPO%" add -A -- data/data.json

if errorlevel 1 goto PUSH_ERROR

git -C "%DATA_REPO%" diff --cached --quiet

if not errorlevel 1 (
    echo No changes to data/data.json to push.
    goto END
)

:: Create commit
for /f "tokens=1-3 delims=/ " %%a in ("%date%") do set "DATE_PART=%%c-%%b-%%a"
for /f "tokens=1-3 delims=:." %%a in ("%time%") do set "TIME_PART=%%a:%%b:%%c"

git -C "%DATA_REPO%" commit -m "Sync study data (%DATE_PART% %TIME_PART%)"

if errorlevel 1 goto PUSH_ERROR

:: Push to GitHub
git -C "%DATA_REPO%" push "%REMOTE_NAME%" "%BRANCH_NAME%"

if errorlevel 1 (
    echo Push failed. Rebasing and retrying...

    git -C "%DATA_REPO%" pull --rebase --autostash "%REMOTE_NAME%" "%BRANCH_NAME%"

    if errorlevel 1 goto PUSH_ERROR

    git -C "%DATA_REPO%" push "%REMOTE_NAME%" "%BRANCH_NAME%"

    if errorlevel 1 goto PUSH_ERROR
)

echo GitHub sync complete.
goto END

:: ==================================================
:: Error handling
:: ==================================================

:PUSH_ERROR

echo.
echo WARNING: GitHub synchronisation failed.
echo Your local data should still be available.

:: ==================================================
:: Exit
:: ==================================================

:END

echo.
echo Study Tracker closed.

exit /b %APP_STATUS%
