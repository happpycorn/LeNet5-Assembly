@echo off
REM build.bat - assembles/links FinalProject/src/%1.asm using the course
REM toolchain in windbg/tools/. Usage: build.bat io_test
REM Output goes to FinalProject/build/.

if "%1"=="" (
    echo Usage: build.bat ^<name-without-.asm^>
    exit /b 1
)

set TOOLS=..\windbg\tools
set SRC=src\%1.asm
set OUT=build\%1

if not exist build mkdir build

%TOOLS%\ML.EXE /c /coff /Zi /I "%TOOLS%" /Fo"%OUT%.obj" %SRC%
if errorlevel 1 goto terminate

REM NOTE: /debug is intentionally omitted here. Irvine32.lib's floatio.obj
REM (pulled in by WriteFloat/ReadFloat) has debug info that trips the
REM linker with "LNK1103: debugging information corrupt" when /debug is
REM combined with it. Drop /debug for anything that touches float I/O.
%TOOLS%\LINK.EXE /INCREMENTAL:no /subsystem:console /entry:start /out:%OUT%.exe %OUT%.obj %TOOLS%\Kernel32.Lib %TOOLS%\Irvine32.lib %TOOLS%\User32.Lib
if errorlevel 1 goto terminate

echo.
echo Build OK: %OUT%.exe

:terminate
