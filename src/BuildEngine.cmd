@echo off
setlocal
pushd "%~dp0" || exit /b 1

set "TOOLS=..\..\Tools\windbg\tools"
set "OBJDIR=%TEMP%\lenet-objects-%RANDOM%-%RANDOM%"
if not exist "..\Demo\input\" mkdir "..\Demo\input"
if not exist "..\Demo\input\" goto failed
mkdir "%OBJDIR%" || goto failed

for %%M in (main activation io_utils layer_conv layer_gemv layer_pool) do (
    "%TOOLS%\ML.EXE" /nologo /c /coff /I "%TOOLS%" /Fo"%OBJDIR%\%%M.obj" %%M.asm
    if errorlevel 1 goto cleanup_failed
)

"%TOOLS%\LINK.EXE" /nologo /INCREMENTAL:no /subsystem:console /entry:start /out:"..\Demo\2-Recognize.exe" ^
    "%OBJDIR%\main.obj" "%OBJDIR%\activation.obj" "%OBJDIR%\io_utils.obj" ^
    "%OBJDIR%\layer_conv.obj" "%OBJDIR%\layer_gemv.obj" "%OBJDIR%\layer_pool.obj" ^
    "%TOOLS%\Kernel32.Lib" "%TOOLS%\Irvine32.lib" "%TOOLS%\User32.Lib"
if errorlevel 1 goto cleanup_failed

echo Built FinalProject\Demo\2-Recognize.exe
set "RESULT=0"
goto cleanup

:cleanup_failed
set "RESULT=1"
:cleanup
for %%M in (main activation io_utils layer_conv layer_gemv layer_pool) do (
    if exist "%OBJDIR%\%%M.obj" del /q "%OBJDIR%\%%M.obj"
)
rmdir "%OBJDIR%"
popd
exit /b %RESULT%

:failed
popd
exit /b 1
