@echo off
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

if "%2"=="" (
    echo Usage: build.bat ^<exe-name^> ^<module1^> [module2] ...
    exit /b 1
)

set TOOLS=..\windbg\tools
set EXENAME=%1
shift

if not exist build mkdir build

set OBJLIST=
:assembleLoop
if "%1"=="" goto doLink
for %%F in (%1) do set MODNAME=%%~nF
%TOOLS%\ML.EXE /c /coff /I "%TOOLS%" /I "src" /Fo"build\%MODNAME%.obj" %1.asm
if errorlevel 1 goto terminate
set OBJLIST=%OBJLIST% build\%MODNAME%.obj
shift
goto assembleLoop

:doLink
REM NOTE: no /debug -- Irvine32.lib's floatio.obj (WriteFloat/ReadFloat)
REM trips LINK.EXE's "LNK1103: debugging information corrupt" when /debug
REM is used, so we just don't ask for debug info here.
%TOOLS%\LINK.EXE /INCREMENTAL:no /subsystem:console /entry:start /out:build\%EXENAME%.exe %OBJLIST% %TOOLS%\Kernel32.Lib %TOOLS%\Irvine32.lib %TOOLS%\User32.Lib
if errorlevel 1 goto terminate

echo.
echo Build OK: build\%EXENAME%.exe

:terminate
