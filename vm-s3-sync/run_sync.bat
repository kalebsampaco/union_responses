@echo off
setlocal

REM Ejecuta el sincronizador desde el directorio actual
cd /d %~dp0
python sync_to_s3.py --config config.json

endlocal
