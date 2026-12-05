@echo off
rem Abre o desinstalador (janela). Para o modo texto: DESINSTALAR.bat -SemJanela [-RemoverTraducao]
if "%~1"=="" (
  start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0desinstalar.ps1"
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0desinstalar.ps1" %*
)
