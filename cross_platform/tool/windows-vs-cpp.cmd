@echo off
rem Installs what the Windows build of Kumanda needs: the "Desktop development with C++"
rem workload of Visual Studio 2026. Double-click; Windows asks for administrator approval.
set "SELF=%~f0"
rem High integrity (S-1-16-12288) means the window already runs as administrator.
whoami /groups | find "S-1-16-12288" >nul
if errorlevel 1 (
  if "%~1"=="elevated" (
    echo Yonetici izni alinamadi. Dosyaya sag tiklayip "Yonetici olarak calistir"i sec.
    pause
    exit /b 1
  )
  powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath $env:SELF -ArgumentList 'elevated'"
  exit /b
)
set VSI="C:\Program Files (x86)\Microsoft Visual Studio\Installer\setup.exe"
for /f "usebackq delims=" %%i in (`"C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath`) do set VSPATH=%%i
if not defined VSPATH (
  echo Visual Studio bulunamadi. Once Visual Studio Community kurulmali.
  pause
  exit /b 1
)
echo Visual Studio: %VSPATH%
echo C++ masaustu gelistirme bileseni kuruluyor; birkac GB indirilecek...
%VSI% modify --installPath "%VSPATH%" --add Microsoft.VisualStudio.Workload.NativeDesktop --includeRecommended --passive --norestart
echo Bitti (kod %ERRORLEVEL%). Bu pencereyi kapatabilirsin.
echo %ERRORLEVEL% > "%USERPROFILE%\vs-cpp-done.txt"
pause
