@echo off
setlocal EnableExtensions
cd /d "%~dp0" || exit /b 1

set "FRONTEND_PORT_MAP=127.0.0.1:8080"
set "BACKEND_PORT_MAP=127.0.0.1:13000"
set "DB_PORT_MAP=127.0.0.1:13306"
set "DEMO_URL=http://localhost:8080"

where docker.exe >nul 2>&1
if errorlevel 1 (
    echo Docker is missing. Install Docker Desktop, open it, and try again.
    goto failed
)

docker.exe info >nul 2>&1
if errorlevel 1 (
    echo Open Docker Desktop and wait until its engine is running. Then try again.
    goto failed
)

docker.exe compose version >nul 2>&1
if errorlevel 1 (
    echo Docker Compose is missing. Update Docker Desktop and try again.
    goto failed
)

if /i "%~1"=="stop" goto stop

echo Starting the app. The first start can take a few minutes.
docker.exe compose -f docker/docker-compose.yml up -d --build --wait --wait-timeout 90
if errorlevel 1 (
    echo.
    echo The app did not start. Read the Docker error above.
    echo If it says a port is already in use, close the app using 8080, 13000, or 13306.
    echo If Docker could not download an image, check your Internet connection.
    echo Then double-click Start-Demo.cmd again.
    goto failed
)

echo Checking that the app can reach MySQL...
curl.exe --noproxy "*" --fail --silent --retry 20 --retry-delay 3 --retry-connrefused --connect-timeout 3 --max-time 5 "%DEMO_URL%/health/ready" >nul 2>&1
if errorlevel 1 (
    echo MySQL readiness did not pass. Open Docker Desktop, select the app under Containers,
    echo and check the db and backend logs for the error. Then run Start-Demo.cmd again.
    goto failed
)

echo App ready at %DEMO_URL%
start "" "%DEMO_URL%"
if errorlevel 1 (
    echo Open %DEMO_URL% in your browser.
    pause
)
exit /b 0

:stop
docker.exe compose -f docker/docker-compose.yml down
if errorlevel 1 (
    echo Docker could not stop the demo. Read the error above and try again.
    goto failed
)
echo Demo stopped. Your saved items are kept.
pause
exit /b 0

:failed
echo.
pause
exit /b 1
