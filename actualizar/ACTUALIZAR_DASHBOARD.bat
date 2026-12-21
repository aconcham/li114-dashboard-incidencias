@echo off
rem DOBLE CLIC: publica en el dashboard el Excel "Resumen de incidencias" mas reciente de Descargas.
rem La primera vez instala todo lo necesario. Tambien se puede arrastrar el Excel encima de este archivo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0actualizar_dashboard.ps1" %*
echo.
pause
