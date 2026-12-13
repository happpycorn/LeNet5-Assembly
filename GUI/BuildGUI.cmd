@echo off
setlocal
pushd "%~dp0" || exit /b 1

set "FRAMEWORK=%SystemRoot%\Microsoft.NET\Framework\v4.0.30319"
"%FRAMEWORK%\csc.exe" /nologo /target:winexe /codepage:65001 /out:DigitPad.exe ^
    /reference:"%FRAMEWORK%\WPF\PresentationFramework.dll" ^
    /reference:"%FRAMEWORK%\WPF\PresentationCore.dll" ^
    /reference:"%FRAMEWORK%\WPF\WindowsBase.dll" ^
    /reference:"%FRAMEWORK%\System.Xaml.dll" ^
    /resource:DigitPad.xaml,DigitPad.xaml DigitPad.cs
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%
