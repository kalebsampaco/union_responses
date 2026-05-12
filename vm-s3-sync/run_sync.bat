@echo off
setlocal enabledelayedexpansion

REM Ejecuta el sincronizador desde el directorio actual
cd /d %~dp0

REM Crear carpeta de logs si no existe
set LOG_DIR=%~dp0logs
if not exist "%LOG_DIR%" (
    mkdir "%LOG_DIR%"
    if errorlevel 1 (
        echo [ERROR] No se puede crear carpeta de logs: %LOG_DIR%
        exit /b 1
    )
)

REM Generar timestamp para el log diario
for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set RUN_TS=%%i
set LOG_FILE=%LOG_DIR%\run_%RUN_TS%.log

REM Perfil por defecto para automatizacion (evita dependencia de SSO)
if not defined AWS_PROFILE set AWS_PROFILE=union-responses-automation
if not defined AWS_REGION set AWS_REGION=us-east-1
if not defined SYNC_LOG_LEVEL set SYNC_LOG_LEVEL=INFO

call :log [INFO] ============================================================
call :log [INFO] INICIO DE SINCRONIZACION: %DATE% %TIME%
call :log [INFO] Perfil AWS: %AWS_PROFILE%
call :log [INFO] Region AWS: %AWS_REGION%
call :log [INFO] Nivel log Python: %SYNC_LOG_LEVEL%
call :log [INFO] Log file: %LOG_FILE%
call :log [INFO] Directorio actual: %CD%
call :log [INFO] ============================================================

REM Resolver interprete de Python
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

REM Validar archivo de configuracion
if not exist "%~dp0config.json" (
    call :log [ERROR] Archivo de configuracion no encontrado: %~dp0config.json
    call :tail_log
    exit /b 1
)
call :log [INFO] Configuracion encontrada: %~dp0config.json

REM Validar credenciales AWS
call :log [INFO] Validando credenciales AWS perfil=%AWS_PROFILE%
aws sts get-caller-identity --profile %AWS_PROFILE% --region %AWS_REGION% >>"%LOG_FILE%" 2>&1
if errorlevel 1 (
    call :log [ERROR] Credenciales AWS invalidas o expiradas para el perfil %AWS_PROFILE%.
    call :tail_log
    exit /b 1
)
call :log [INFO] Credenciales AWS validas

REM Ejecutar proceso de sincronizacion
call :log [INFO] Ejecutando sync_to_s3.py --config config.json
if "%PYTHON_MODE%"=="exe" goto :run_python_exe
if "%PYTHON_MODE%"=="py" goto :run_python_py
goto :run_python_system

:run_python_exe
"%PYTHON_EXE%" "%~dp0sync_to_s3.py" --config "%~dp0config.json" >>"%LOG_FILE%" 2>&1
goto :after_python_run

:run_python_py
py -3 "%~dp0sync_to_s3.py" --config "%~dp0config.json" >>"%LOG_FILE%" 2>&1
goto :after_python_run

:run_python_system
python "%~dp0sync_to_s3.py" --config "%~dp0config.json" >>"%LOG_FILE%" 2>&1

:after_python_run
set PYTHON_EXIT_CODE=!errorlevel!
if !PYTHON_EXIT_CODE! neq 0 (
    call :log [ERROR] La ejecucion de sync_to_s3.py fallo. Exit code=!PYTHON_EXIT_CODE!
    call :tail_log
    call :show_run_csv_errors
    exit /b !PYTHON_EXIT_CODE!
)

call :log [OK] Proceso completado correctamente.
endlocal
exit /b 0

:log
echo %*
>>"%LOG_FILE%" echo %*
exit /b 0

:tail_log
echo.
echo ======== CONTENIDO DEL LOG ultimas 120 lineas ========
powershell -NoProfile -Command "if (Test-Path '%LOG_FILE%') { Get-Content -Path '%LOG_FILE%' -Tail 120 } else { 'Log file not found: %LOG_FILE%' }"
echo ======== FIN DEL LOG ========
exit /b 0

:show_run_csv_errors
echo.
echo ======== ERRORES DETALLADOS DE LA EJECUCION ========
powershell -NoProfile -Command "$runId=(Select-String -Path '%LOG_FILE%' -Pattern 'Resumen run_id=([0-9TZ]+)' | Select-Object -Last 1).Matches.Groups[1].Value; if (-not $runId) { 'No se encontro run_id en el log'; exit 0 }; $csv=Join-Path '%LOG_DIR%' ('run_' + $runId + '.csv'); if (-not (Test-Path $csv)) { 'No se encontro CSV de run: ' + $csv; exit 0 }; 'CSV de run: ' + $csv; Import-Csv $csv | Where-Object { $_.status -eq 'error' } | Select-Object -First 15 file_path,reason | Format-Table -AutoSize"
echo ======== FIN ERRORES DETALLADOS ========
exit /b 0
