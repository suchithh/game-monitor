param([switch]$Acer)
$ErrorActionPreference = 'Stop'
$directory = Join-Path $env:LOCALAPPDATA 'Game Monitor Community'
if (Test-Path $directory) { throw "Already installed at $directory. Exit the tray app before updating its files." }
if ($Acer -and (Get-ScheduledTask -TaskName 'PredatorSense Game Watcher' -ErrorAction SilentlyContinue)) {
    throw 'An Acer watcher is already installed. Use a single watcher.'
}
New-Item -ItemType Directory $directory | Out-Null
Copy-Item "$PSScriptRoot\Watch.ps1" $directory
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$exe = Join-Path $directory 'GameMonitor.exe'
& "$framework\csc.exe" /nologo /target:winexe /optimize+ "/out:$exe" "/win32icon:$PSScriptRoot\GameMonitor.ico" "$PSScriptRoot\GameMonitor.cs"
if ($LASTEXITCODE) { throw 'Compilation failed.' }
New-Item -ItemType File (Join-Path $directory 'Games.txt') | Out-Null

if ($Acer) {
    $watch = Join-Path $directory 'Watch.ps1'
    & $watch -Discover
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action = New-ScheduledTaskAction -Execute "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument ('-NoProfile -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "' + $watch + '"')
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([timespan]::Zero) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName 'PredatorSense Game Watcher' -Action $action -Trigger $trigger -Principal $principal -Settings $settings | Out-Null
    Start-ScheduledTask -TaskName 'PredatorSense Game Watcher'
}

$link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Startup')) 'Game Monitor Community.lnk'))
$link.TargetPath = $exe
$link.Save()
Start-Process $exe
