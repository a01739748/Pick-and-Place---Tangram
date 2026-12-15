@echo off
REM Crea la llave SSH de ESTA computadora (Windows) y la instala en la Raspberry.
REM Te pide la contrasena de la Raspberry UNA vez; despues MATLAB entra sin contrasena.
REM
REM   llave_windows.bat                 (Raspberry en RED_Tangram: 192.168.50.1)
REM   llave_windows.bat rpi5-A01413199.local
REM
REM Antes: conecta esta computadora al Wi-Fi RED_Tangram (clave Tangram2026).
setlocal
set "HOST=%~1"
if "%HOST%"=="" set "HOST=192.168.50.1"
set "USUARIO=a01413199"
set "LLAVE=%USERPROFILE%\.ssh\tangram_pi"

where ssh >nul 2>nul || (echo No esta el cliente ssh. Instala "Cliente OpenSSH" en Configuracion ^> Aplicaciones ^> Caracteristicas opcionales. & exit /b 1)
if not exist "%USERPROFILE%\.ssh" mkdir "%USERPROFILE%\.ssh"
if not exist "%LLAVE%" (
    echo Creando llave %LLAVE% ...
    ssh-keygen -t ed25519 -f "%LLAVE%" -N "" -C tangram-windows || exit /b 1
)
echo.
echo Instalando la llave en %USUARIO%@%HOST% (escribe la contrasena de la Raspberry):
type "%LLAVE%.pub" | ssh -o StrictHostKeyChecking=accept-new %USUARIO%@%HOST% "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys" || exit /b 1
echo.
echo Probando sin contrasena:
ssh -i "%LLAVE%" -o BatchMode=yes %USUARIO%@%HOST% "hostname && activar_tangram.sh"
endlocal
