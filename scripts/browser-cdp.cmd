@echo off
setlocal
node "%~dp0browser.js" %*
exit /b %errorlevel%
