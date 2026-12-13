@echo off
setlocal
REM build.bat - assembles one or more FinalProject/*.asm modules (given as
REM paths relative to FinalProject\, no .asm extension) and links them into
REM one .exe, using the course toolchain in windbg/tools/.
REM
REM Usage: build.bat <exe-name> <module1> [module2] [module3] ...
REM   e.g. build.bat io_utils_test tests\io_utils_test src\io_utils
REM        (assembles tests\io_utils_test.asm + src\io_utils.asm,
REM         links both into build\io_utils_test.exe)
REM
REM Real modules that other code depends on live in src\; standalone test
REM programs (each with their own main) live in tests\.

set "LENET_MODULES=src\main src\activation src\io_utils src\layer_conv src\layer_gemv src\layer_pool"
if /I "%~1"=="demo" goto buildDemo
if /I "%~1"=="presentation" goto buildPresentation
if /I "%~1"=="gui" goto buildGui

if "%2"=="" (
    echo Usage: build.bat demo
    echo Usage: build.bat presentation
    echo Usage: build.bat gui
    echo Usage: build.bat ^<exe-name^> ^<module1^> [module2] ...
    exit /b 1
)

set TOOLS=..\windbg\tools
set EXENAME=%1
shift

set "OBJDIR=build"
if defined LENET_ASM_DEFINES set "OBJDIR=build\demo-obj"
if defined LENET_OBJDIR set "OBJDIR=%LENET_OBJDIR%"
if not exist "%OBJDIR%\" mkdir "%OBJDIR%"

set OBJLIST=
:assembleLoop
if "%1"=="" goto doLink
for %%F in (%1) do set MODNAME=%%~nF
%TOOLS%\ML.EXE /c /coff %LENET_ASM_DEFINES% /I "%TOOLS%" /I "src" /Fo"%OBJDIR%\%MODNAME%.obj" %1.asm
if errorlevel 1 exit /b 1
set OBJLIST=%OBJLIST% %OBJDIR%\%MODNAME%.obj
shift
goto assembleLoop

:doLink
REM NOTE: no /debug -- Irvine32.lib's floatio.obj (WriteFloat/ReadFloat)
REM trips LINK.EXE's "LNK1103: debugging information corrupt" when /debug
REM is used, so we just don't ask for debug info here.
%TOOLS%\LINK.EXE /INCREMENTAL:no /subsystem:console /entry:start /out:build\%EXENAME%.exe %OBJLIST% %TOOLS%\Kernel32.Lib %TOOLS%\Irvine32.lib %TOOLS%\User32.Lib
if errorlevel 1 exit /b 1

echo.
echo Build OK: build\%EXENAME%.exe
exit /b 0

:buildDemo
pushd "%~dp0" || exit /b 1
call :stageDemo
set "DEMO_STATUS=%ERRORLEVEL%"
popd
exit /b %DEMO_STATUS%

:stageDemo
set "LENET_ASM_DEFINES=/DDEMO_MODE"
call "%~f0" lenet-demo %LENET_MODULES%
if errorlevel 1 exit /b 1
if not exist "build\demo\input\" mkdir "build\demo\input"
if not exist "build\demo\input\" exit /b 1
copy /y "build\lenet-demo.exe" "build\demo\lenet.exe" >nul || exit /b 1
copy /y "data\weights.bin" "build\demo\weights.bin" >nul || exit /b 1
copy /y "demo\run-demo.ps1" "build\demo\run-demo.ps1" >nul || exit /b 1
copy /y "demo\example.png" "build\demo\example.png" >nul || exit /b 1
echo Demo ready: build\demo
exit /b 0

:buildPresentation
pushd "%~dp0" || exit /b 1
call :stagePresentation
set "DEMO_STATUS=%ERRORLEVEL%"
popd
exit /b %DEMO_STATUS%

:stagePresentation
set "LENET_ASM_DEFINES=/DDEMO_MODE /DPRESENTATION_MODE"
set "LENET_OBJDIR=build\presentation-obj"
call "%~f0" lenet-presentation %LENET_MODULES%
if errorlevel 1 exit /b 1
if not exist "..\Demo\input\" mkdir "..\Demo\input" || exit /b 1
xcopy /Y /I /Q "demo\sample-photos\*" "..\Demo\sample-photos\" >nul || exit /b 1
copy /y "build\lenet-presentation.exe" "..\Demo\2-Recognize.exe" >nul || exit /b 1
echo Presentation ready: Demo\2-Recognize.exe
exit /b 0

:buildGui
pushd "%~dp0" || exit /b 1
set "GUI_DIR=build\gui"
if /I "%~2"=="presentation" set "GUI_DIR=build\presentation"
call :stageGui
set "GUI_STATUS=%ERRORLEVEL%"
popd
exit /b %GUI_STATUS%

:stageGui
set "LENET_ASM_DEFINES=/DGUI_MODE"
set "LENET_OBJDIR=build\gui-obj"
call "%~f0" lenet-worker %LENET_MODULES%
if errorlevel 1 exit /b 1
if not exist "%GUI_DIR%\" mkdir "%GUI_DIR%"
copy /y "build\lenet-worker.exe" "%GUI_DIR%\lenet-worker.exe" >nul || exit /b 1
copy /y "data\weights.bin" "%GUI_DIR%\weights.bin" >nul || exit /b 1
set "FRAMEWORK=%SystemRoot%\Microsoft.NET\Framework\v4.0.30319"
"%FRAMEWORK%\csc.exe" /nologo /target:winexe /codepage:65001 /out:"%GUI_DIR%\DigitPad.exe" ^
    /reference:"%FRAMEWORK%\WPF\PresentationFramework.dll" ^
    /reference:"%FRAMEWORK%\WPF\PresentationCore.dll" ^
    /reference:"%FRAMEWORK%\WPF\WindowsBase.dll" ^
    /reference:"%FRAMEWORK%\System.Xaml.dll" ^
    /resource:gui\DigitPad.xaml,DigitPad.xaml gui\DigitPad.cs || exit /b 1
echo GUI ready: %GUI_DIR%\DigitPad.exe
exit /b 0
