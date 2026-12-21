@echo off
setlocal
pushd "%~dp0" || exit /b 1

set "TOOLS=%~dp0..\tools"
if defined LENET_MASM_TOOLS set "TOOLS=%LENET_MASM_TOOLS%"
for %%F in (ML.EXE LINK.EXE Irvine32.inc SmallWin.inc VirtualKeys.inc Irvine32.lib Kernel32.Lib User32.Lib) do (
    if not exist "%TOOLS%\%%F" (
        echo Missing %%F. Set LENET_MASM_TOOLS or install the toolchain in tools. 1>&2
        goto failed
    )
)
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

if not exist "..\Demo\2-Recognize.exe" goto cleanup_failed
echo Built Demo\2-Recognize.exe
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
