@echo off
chcp 65001 >nul
title Ozan - iPhone'a USB ile kurulum
cd /d "%~dp0"
echo.
echo === Ozan USB kurulumu ===
echo iPhone USB ile takili ve kilidi acik olsun. "Bu bilgisayara guven" cikarsa Guven de.
echo.

rem En yeni indirilen Ozan*.ipa dosyasini kullan ("Ozan (1).ipa" gibi kopyalar dahil)
set "IPA="
for /f "delims=" %%F in ('dir /b /o-d "Ozan*.ipa" 2^>nul') do if not defined IPA set "IPA=%%F"
if not defined IPA (
  echo [HATA] Ozan.ipa bu klasorde yok: %~dp0
  pause & exit /b 1
)
echo Kurulacak dosya: %IPA%

set PY=
set "P312=%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
if exist "%P312%" set "PY="%P312%""
if not defined PY ( py -3 -c "import sys" >nul 2>nul && set "PY=py -3" )
if not defined PY ( python -c "import sys" >nul 2>nul && set "PY=python" )
if not defined PY (
  echo [1/4] Python yok, winget ile kuruluyor. Bir-iki dakika surebilir...
  winget install -e --id Python.Python.3.12 --scope user --accept-source-agreements --accept-package-agreements
  if exist "%P312%" set "PY="%P312%""
)
if not defined PY (
  echo [HATA] Python kurulamadi. Pencereyi kapatip bu dosyayi tekrar calistir.
  pause & exit /b 1
)
echo [1/4] Python: & %PY% --version || ( echo [HATA] Python calismadi. & pause & exit /b 1 )

echo.
echo [2/4] pymobiledevice3 kuruluyor (iPhone ile USB uzerinden konusan arac)...
%PY% -m pip install -q --upgrade pymobiledevice3 || ( echo [HATA] pip kurulumu basarisiz. & pause & exit /b 1 )

echo.
echo [3/4] iPhone araniyor...
%PY% -m pymobiledevice3 usbmux list
if errorlevel 1 (
  echo.
  echo iPhone gorunmedi. Apple'in USB servisi eksik olabilir.
  echo Microsoft Store'dan Apple Devices kuruluyor...
  winget install -e --id 9NP83LWLPZ9K --source msstore --accept-source-agreements --accept-package-agreements
  echo Kurulum bitince iPhone'u cikarip tekrar tak, sonra bu dosyayi yeniden calistir.
  pause & exit /b 1
)

echo.
echo [4/4] Ozan yukleniyor...
%PY% -m pymobiledevice3 apps install "%IPA%"
if errorlevel 1 (
  echo.
  echo [HATA] Yukleme basarisiz. Bu pencerenin ekran goruntusunu Claude'a at.
) else (
  echo.
  echo TAMAM: Ozan iPhone'a yuklendi. Ana ekrana bak.
)
echo.
pause
