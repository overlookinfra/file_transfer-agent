@echo off
setlocal
rem The installer of the OpenVox agent records its install directory in the
rem registry. OpenBolt's PowerShell shell looks it up the same way.
for /f "skip=2 tokens=2,*" %%a in ('%SystemRoot%\System32\reg.exe query "HKLM\Software\Puppet Labs\Puppet" /v RememberedInstallDir64 2^>nul') do set "install_dir=%%b"
if not defined install_dir for /f "skip=2 tokens=2,*" %%a in ('%SystemRoot%\System32\reg.exe query "HKLM\Software\Puppet Labs\Puppet" /v RememberedInstallDir 2^>nul') do set "install_dir=%%b"
rem The Choria server starts this agent without the ProgramFiles environment variable.
if not defined install_dir set "install_dir=C:\Program Files\Puppet Labs\Puppet"
"%install_dir%\puppet\bin\ruby.exe" --disable-gems "%~dp0file_transfer" %*
