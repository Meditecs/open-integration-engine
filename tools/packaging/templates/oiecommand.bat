@echo off
setlocal
set "DIR_BASE=%~dp0"
set "JAVA_CMD=java"
if exist "%DIR_BASE%jre\bin\java.exe" (
    set "JAVA_CMD=%DIR_BASE%jre\bin\java.exe"
)
pushd "%DIR_BASE%"
"%JAVA_CMD%" -jar "%DIR_BASE%mirth-cli-launcher.jar" %*
popd
