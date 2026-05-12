@echo off
setlocal enabledelayedexpansion

cd /d %~dp0

set LOG_DIR=%~dp0logs\request
if not exist "%LOG_DIR%" (
    mkdir "%LOG_DIR%"
    if errorlevel 1 (
        echo [ERROR] No se puede crear carpeta de logs: %LOG_DIR%
        exit /b 1
    )
)

for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set RUN_TS=%%i
set LOG_FILE=%LOG_DIR%\run_request_%RUN_TS%.log

if not defined AWS_PROFILE set AWS_PROFILE=union-responses-automation
if not defined AWS_REGION set AWS_REGION=us-east-1
if not defined SYNC_LOG_LEVEL set SYNC_LOG_LEVEL=INFO

call :log [INFO] ============================================================
call :log [INFO] INICIO DE SINCRONIZACION REQUEST: %DATE% %TIME%
call :log [INFO] Perfil AWS: %AWS_PROFILE%
call :log [INFO] Region AWS: %AWS_REGION%
call :log [INFO] Nivel log Python: %SYNC_LOG_LEVEL%
call :log [INFO] Log file: %LOG_FILE%
call :log [INFO] Directorio actual: %CD%
call :log [INFO] ============================================================

set PYTHON_MODE=
set PYTHON_EXE=

if exist "%~dp0.venv\Scripts\python.exe" (
    set PYTHON_MODE=exe
    set PYTHON_EXE=%~dp0.venv\Scripts\python.exe
)

if not defined PYTHON_MODE (
    where py >nul 2>&1
    if not errorlevel 1 (
        set PYTHON_MODE=py
    )
)

if not defined PYTHON_MODE (
    where python >nul 2>&1
    if not errorlevel 1 (
        set PYTHON_MODE=python
    )
)

if not defined PYTHON_MODE (
    call :log [ERROR] No se encontro Python en el sistema.
    exit /b 1
)

call :log [INFO] Python mode detectado: %PYTHON_MODE%
if "%PYTHON_MODE%"=="exe" goto :python_version_exe
if "%PYTHON_MODE%"=="py" goto :python_version_py
goto :python_version_system

:python_version_exe
call :log [INFO] Python executable: %PYTHON_EXE%
"%PYTHON_EXE%" --version >>"%LOG_FILE%" 2>&1
goto :after_python_version

:python_version_py
call :log [INFO] Usando py launcher python 3
py -3 --version >>"%LOG_FILE%" 2>&1
goto :after_python_version

:python_version_system
call :log [INFO] Usando python del sistema
python --version >>"%LOG_FILE%" 2>&1

:after_python_version

if not exist "%~dp0config.request.json" (
    call :log [ERROR] Archivo de configuracion no encontrado: %~dp0config.request.json
    call :tail_log
    exit /b 1
)
call :log [INFO] Configuracion encontrada: %~dp0config.request.json

call :log [INFO] Validando credenciales AWS perfil=%AWS_PROFILE%
aws sts get-caller-identity --profile %AWS_PROFILE% --region %AWS_REGION% >>"%LOG_FILE%" 2>&1
if errorlevel 1 (
    call :log [ERROR] Credenciales AWS invalidas o expiradas para el perfil %AWS_PROFILE%.
    call :tail_log
    exit /b 1
)
call :log [INFO] Credenciales AWS validas

call :log [INFO] Ejecutando sync_request_to_s3.py --config config.request.json
if "%PYTHON_MODE%"=="exe" goto :run_python_exe
if "%PYTHON_MODE%"=="py" goto :run_python_py
goto :run_python_system

:run_python_exe
"%PYTHON_EXE%" "%~dp0sync_request_to_s3.py" --config "%~dp0config.request.json" >>"%LOG_FILE%" 2>&1
goto :after_python_run

:run_python_py
py -3 "%~dp0sync_request_to_s3.py" --config "%~dp0config.request.json" >>"%LOG_FILE%" 2>&1
goto :after_python_run

:run_python_system
python "%~dp0sync_request_to_s3.py" --config "%~dp0config.request.json" >>"%LOG_FILE%" 2>&1

:after_python_run
set PYTHON_EXIT_CODE=!errorlevel!
if !PYTHON_EXIT_CODE! neq 0 (
    call :log [ERROR] La ejecucion de sync_request_to_s3.py fallo. Exit code=!PYTHON_EXIT_CODE!
    call :tail_log
    exit /b !PYTHON_EXIT_CODE!
)

call :log [OK] Proceso REQUEST completado correctamente.
endlocal
exit /b 0

:log
echo %*
>>"%LOG_FILE%" echo %*
exit /b 0

:tail_log
echo.
echo ======== CONTENIDO DEL LOG REQUEST ultimas 120 lineas ========
powershell -NoProfile -Command "if (Test-Path '%LOG_FILE%') { Get-Content -Path '%LOG_FILE%' -Tail 120 } else { 'Log file not found: %LOG_FILE%' }"
echo ======== FIN DEL LOG ========
exit /b 0
