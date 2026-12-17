
@echo off
setlocal EnableExtensions

:: ==================================================
:: Configuration
:: ==================================================

set "SCRIPT_DIR=%~dp0"
set "REMOTE_NAME=origin"
set "BRANCH_NAME=main"

:: ==================================================
:: Auto-update (set AUTO_UPDATE to true to pull the latest code at startup)
:: ==================================================

rem Data repo: the study-tracker-data folder next to this one (set DATA_REPO to override).
rem Resolved first because the auto-update setting is read from it.
if not defined DATA_REPO set "DATA_REPO=%SCRIPT_DIR%..\study-tracker-data"
for %%i in ("%DATA_REPO%") do set "DATA_REPO=%%~fi"
if "%DATA_REPO:~-1%"=="\" set "DATA_REPO=%DATA_REPO:~0,-1%"

rem AUTO_UPDATE order: environment variable, then <data folder>\auto-update.txt (contains true or false), then false.
if not defined AUTO_UPDATE if exist "%DATA_REPO%\auto-update.txt" set /p AUTO_UPDATE=<"%DATA_REPO%\auto-update.txt"
if not defined AUTO_UPDATE set "AUTO_UPDATE=false"
set "AUTO_UPDATE=%AUTO_UPDATE: =%"
set "CODE_REPO_URL=https://github.com/Stedel1-dev/study-tracker-code"
set "CODE_BRANCH=main"

if /i not "%AUTO_UPDATE%"=="true" goto SKIP_UPDATE

where git >nul 2>nul
if errorlevel 1 (
    echo Auto-update: git is not installed. Skipping update.
    goto SKIP_UPDATE
)

if not exist "%SCRIPT_DIR%.git" (
    echo Auto-update: %SCRIPT_DIR% is not a git clone. Skipping update.
    goto SKIP_UPDATE
)

echo.
echo Checking for updates...

set "OLD_HEAD="
set "NEW_HEAD="
for /f %%h in ('git -C "%SCRIPT_DIR%." rev-parse HEAD 2^>nul') do set "OLD_HEAD=%%h"

git -C "%SCRIPT_DIR%." pull --ff-only "%CODE_REPO_URL%" "%CODE_BRANCH%"

if errorlevel 1 (
    echo Warning: update failed. Continuing with the current version.
    goto SKIP_UPDATE
)

for /f %%h in ('git -C "%SCRIPT_DIR%." rev-parse HEAD 2^>nul') do set "NEW_HEAD=%%h"

:: This launcher may itself have just changed, so run the new copy and stop.
if defined OLD_HEAD if not "%OLD_HEAD%"=="%NEW_HEAD%" (
    echo Updated; restarting launcher...
    set "AUTO_UPDATE=false"
    call "%~f0"
    exit /b
)

:SKIP_UPDATE

if not exist "%DATA_REPO%\" goto NO_DATA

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
    rem A pull that stopped on a conflict leaves a rebase half-done; undo it so local data stays intact
    git -C "%DATA_REPO%" rebase --abort >nul 2>nul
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

:: Curriculum files sync too (only if the folder exists - git add fails on a missing path)
if exist "%DATA_REPO%\curriculum\" git -C "%DATA_REPO%" add -A -- curriculum

if errorlevel 1 goto PUSH_ERROR

git -C "%DATA_REPO%" diff --cached --quiet

if errorlevel 1 goto DO_COMMIT

:: Nothing new this session - but upload any earlier commit that never reached GitHub (e.g. made offline)
set "AHEAD=0"
for /f %%c in ('git -C "%DATA_REPO%" rev-list --count "%REMOTE_NAME%/%BRANCH_NAME%..HEAD" 2^>nul') do set "AHEAD=%%c"

if "%AHEAD%"=="0" (
    echo No changes to push.
    goto END
)

echo Uploading earlier changes that were not pushed yet...
goto DO_PUSH

:DO_COMMIT
:: Create commit
for /f "tokens=1-3 delims=/ " %%a in ("%date%") do set "DATE_PART=%%c-%%b-%%a"
for /f "tokens=1-3 delims=:." %%a in ("%time%") do set "TIME_PART=%%a:%%b:%%c"

git -C "%DATA_REPO%" commit -m "Sync study data (%DATE_PART% %TIME_PART%)"

if errorlevel 1 goto PUSH_ERROR

:DO_PUSH
:: Push to GitHub
git -C "%DATA_REPO%" push "%REMOTE_NAME%" "%BRANCH_NAME%"

if errorlevel 1 (
    echo Push rejected or failed. Keeping this device's data and retrying...

    rem Another device pushed in the meantime, or we were offline. This device data wins:
    rem bring their history in but keep our files. Nothing is force-pushed.
    git -C "%DATA_REPO%" fetch "%REMOTE_NAME%" "%BRANCH_NAME%"

    if errorlevel 1 goto PUSH_ERROR

    git -C "%DATA_REPO%" merge -s ours -m "Keep data from this device" FETCH_HEAD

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

:: ==================================================
:: Data folder missing (shown as a message box, because this launcher usually runs with no visible window)
:: ==================================================

:NO_DATA

echo Error: data folder not found: %DATA_REPO%
echo Clone study-tracker-data next to this folder, or set DATA_REPO.

powershell -NoProfile -ExecutionPolicy Bypass -Command "Add-Type -AssemblyName PresentationFramework; [void][System.Windows.MessageBox]::Show(('Study Tracker could not find its data folder:' + [char]10 + $env:DATA_REPO + [char]10 + [char]10 + 'Run the Study Tracker setup again, or put the study-tracker-data folder next to the study-tracker folder.'), 'Study Tracker', 'OK', 'Error')"

exit /b 1
