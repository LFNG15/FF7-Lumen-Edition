@echo off
rem Abre o instalador (janela). Para o modo texto: INSTALAR.bat -SemJanela
if "%~1"=="" (
  start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0instalar.ps1"
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0instalar.ps1" %*
)
