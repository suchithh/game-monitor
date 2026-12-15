param([switch]$Test, [switch]$CycleTest, [switch]$Discover)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
$gameList = Join-Path $PSScriptRoot 'Games.txt'
$pending = Join-Path $PSScriptRoot 'Restore.pending'
$log = Join-Path $PSScriptRoot 'LastError.txt'
$app = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'AcerApp.txt') -ErrorAction SilentlyContinue

function Get-Window {
    $deadline = [datetime]::Now.AddSeconds(35)
    $launched = $false
    do {
        $process = Get-Process PredatorSense -ErrorAction SilentlyContinue |
            Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
        if ($process) {
            return [Windows.Automation.AutomationElement]::FromHandle($process.MainWindowHandle)
        }
        if (!$launched) {
            if (!$app) {
                $app = Get-StartApps | Where-Object { $_.AppID -like 'AcerIncorporated.PredatorSense*!*' } |
                    Select-Object -First 1 -ExpandProperty AppID
                if (!$app) { throw 'PredatorSense is not registered in Start.' }
                Set-Content -LiteralPath (Join-Path $PSScriptRoot 'AcerApp.txt') -Value $app -Encoding UTF8
            }
            $script:openedAcer = $true
            Start-Process explorer.exe -ArgumentList "shell:AppsFolder\$app"
            $launched = $true
        }
        Start-Sleep -Milliseconds 500
    } while ([datetime]::Now -lt $deadline)
    throw 'PredatorSense did not expose its main window.'
}

function Get-Control($window, [string]$id) {
    $condition = [Windows.Automation.PropertyCondition]::new(
        [Windows.Automation.AutomationElement]::AutomationIdProperty, $id)
    $control = $window.FindFirst('Descendants', $condition)
    if (!$control) { throw "PredatorSense control missing: $id" }
    return $control
}

function Get-Selection($window, $id) {
    (Get-Control $window $id).GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern)
}

function Get-GamePreference([string]$key, [string[]]$allowed) {
    $path = Join-Path (Split-Path $gameList) "$key.txt"
    $value = Get-Content -LiteralPath $path -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if ($value -and $value.Trim() -cin $allowed) { return $value.Trim() }
    return $allowed[0]
}

function Set-KeyboardLighting($window, [bool]$gaming) {
    $profile = if ($gaming) { Get-GamePreference Lighting @(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Lighting.options') -Encoding UTF8) } else { Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Lighting.idle') -Encoding UTF8 }
    $combo = Get-Control $window 'home_lighting_profile_ComboBox'
    $selection = $combo.GetCurrentPattern([Windows.Automation.SelectionPattern]::Pattern)
    if ($selection.Current.GetSelection() | Where-Object { $_.Current.Name -eq $profile }) { return }
    $expand = $combo.GetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern)
    $wasCollapsed = $expand.Current.ExpandCollapseState -eq 'Collapsed'
    if ($wasCollapsed) { $expand.Expand() }
    try {
        $name = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty, $profile)
        $type = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty, [Windows.Automation.ControlType]::ListItem)
        $item = $combo.FindFirst('Descendants', [Windows.Automation.AndCondition]::new($name, $type))
        if (!$item) { throw "Keyboard lighting profile missing: $profile" }
        $item.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()
    } finally {
        if ($wasCollapsed -and $expand.Current.ExpandCollapseState -ne 'Collapsed') { $expand.Collapse() }
    }
    if (!($selection.Current.GetSelection() | Where-Object { $_.Current.Name -eq $profile })) {
        throw "PredatorSense did not confirm keyboard lighting profile: $profile"
    }
}

function Update-AcerSettings([bool]$gaming, [switch]$Inspect) {
    $window = Get-Window
    $fan = Get-Selection $window 'FanModeAuto'
    $checkbox = Get-Control $window 'ShowCoolBoosterStatusicon'
    $boost = $checkbox.GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern)
    $gpuId = if ($gaming) { @{ Extreme='ModeTurbo'; Fast='ModeFaster'; Normal='ModeNormal' }[(Get-GamePreference Gpu @(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Gpu.options') -Encoding UTF8))] } else { 'ModeNormal' }
    $gpu = Get-Selection $window $gpuId
    $target = if ($gaming) { Get-GamePreference CoolBoost @('On','Off') } else { 'Off' }
    if ($Inspect) {
        "CoolBoost=$($boost.Current.ToggleState); Auto=$($fan.Current.IsSelected); RequestedGpuSelected=$($gpu.Current.IsSelected)"
        return
    }

    if ($gaming -and $target -eq 'On' -and !$fan.Current.IsSelected) {
        throw 'Automatic game settings require Fan Control set to Auto in PredatorSense.'
    }

    if ($gaming) {
        Set-Content -LiteralPath $pending -Value 'Restore Normal GPU and turn CoolBoost Off.'
    }

    # On exit, turn off CoolBoost even if Acer temporarily locks GPU presets.
    if (!$gaming -and $boost.Current.ToggleState -ne $target) {
        $boost.Toggle()
    }
    if (!$gpu.Current.IsSelected) {
        $gpu.Select()
    }
    if ($gaming -and $boost.Current.ToggleState -ne $target) {
        $boost.Toggle()
    }
    Set-KeyboardLighting $window $gaming
    Start-Sleep -Milliseconds 750
    if (!$gpu.Current.IsSelected -or $boost.Current.ToggleState -ne $target) {
        throw "PredatorSense did not confirm $gpuId and CoolBoost $target."
    }
}

function Set-GameSettings([bool]$gaming, [switch]$Inspect) {
    $script:openedAcer = $false
    try {
        Update-AcerSettings $gaming -Inspect:$Inspect
    } finally {
        if ($script:openedAcer) {
            Get-Process PredatorSense -ErrorAction SilentlyContinue |
                Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | ForEach-Object {
                    [void]$_.CloseMainWindow()
                }
        }
    }
}

if ($Discover) {
    $script:openedAcer = $false
    try {
        $window = Get-Window
        $null = Get-Selection $window 'FanModeAuto'
        $null = Get-Control $window 'ShowCoolBoosterStatusicon'
        $ids = [ordered]@{ Normal='ModeNormal'; Fast='ModeFaster'; Extreme='ModeTurbo' }
        $gpuOptions = @(foreach ($key in $ids.Keys) {
            try { $null = Get-Selection $window $ids[$key]; $key } catch {}
        })
        if ('Normal' -notin $gpuOptions) { throw 'Unsupported PredatorSense GPU controls.' }
        $combo = Get-Control $window 'home_lighting_profile_ComboBox'
        $selection = $combo.GetCurrentPattern([Windows.Automation.SelectionPattern]::Pattern)
        $idle = $selection.Current.GetSelection() | Select-Object -First 1 | ForEach-Object { $_.Current.Name }
        if (!$idle) { throw 'Cannot read the current lighting profile.' }
        $expand = $combo.GetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern)
        $collapsed = $expand.Current.ExpandCollapseState -eq 'Collapsed'
        if ($collapsed) { $expand.Expand() }
        try {
            $type = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty, [Windows.Automation.ControlType]::ListItem)
            $lighting = @($combo.FindAll('Descendants', $type) | ForEach-Object { $_.Current.Name } |
                Where-Object { $_ -and !$_.StartsWith('+') } | Sort-Object -Unique)
        } finally {
            if ($collapsed -and $expand.Current.ExpandCollapseState -ne 'Collapsed') { $expand.Collapse() }
        }
        if ($idle -notin $lighting) { throw 'Cannot verify the lighting profiles.' }
        @($idle) + @($lighting | Where-Object { $_ -ne $idle }) | Set-Content (Join-Path $PSScriptRoot 'Lighting.options') -Encoding UTF8
        Set-Content (Join-Path $PSScriptRoot 'Lighting.idle') $idle -Encoding UTF8
        Set-Content (Join-Path $PSScriptRoot 'Gpu.options') $gpuOptions -Encoding UTF8
        Set-Content (Join-Path $PSScriptRoot 'CoolBoost.options') @('Off','On') -Encoding UTF8
        "Lighting: $($lighting -join ', '); GPU: $($gpuOptions -join ', '); idle lighting: $idle"
    } finally {
        if ($script:openedAcer) {
            Get-Process PredatorSense -ErrorAction SilentlyContinue |
                Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } |
                ForEach-Object { [void]$_.CloseMainWindow() }
        }
    }
    return
}

if ($CycleTest) {
    try {
        Set-GameSettings $true
        'Extreme and CoolBoost On confirmed'
    } finally {
        for ($attempt = 1; $attempt -le 4; $attempt++) {
            try {
                Start-Sleep -Seconds 3
                Set-GameSettings $false
                Remove-Item -LiteralPath $pending -ErrorAction SilentlyContinue
                'Normal and CoolBoost Off confirmed'
                break
            } catch {
                if ($attempt -eq 4) { throw }
            }
        }
    }
    return
}

if ($Test) { Set-GameSettings $true -Inspect; return }
if (!(Test-Path (Join-Path $PSScriptRoot 'CoolBoost.options'))) { throw 'Run Watch.ps1 -Discover first.' }

$mutex = [Threading.Mutex]::new($false, 'Local\PredatorSenseGameWatcher')
try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
if (!$locked) { $mutex.Dispose(); return }
try {
    $applied = $false
    $failedThisSession = $false
    while ($true) {
        $paths = @(Get-Content -LiteralPath $gameList -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { $_.Trim() } |
            Where-Object { $_ -and !$_.StartsWith('#') })
        $running = $false
        foreach ($path in $paths) {
            $name = [IO.Path]::GetFileNameWithoutExtension($path)
            if (Get-Process -Name $name -ErrorAction SilentlyContinue |
                Where-Object { $_.Path -eq $path }) {
                $running = $true
                break
            }
        }
        try {
            if (!$running) {
                $failedThisSession = $false
                if (Test-Path -LiteralPath $pending) {
                    Set-GameSettings $false
                    Remove-Item -LiteralPath $pending
                }
                $applied = $false
            } elseif (!$applied -and !$failedThisSession) {
                Set-GameSettings $true
                $applied = $true
            }
        } catch {
            Set-Content -LiteralPath $log -Value "$(Get-Date -Format o) $($_.Exception.Message)"
            if ($running) { $failedThisSession = $true }
            Start-Sleep -Seconds 10
        }
        Start-Sleep -Seconds 5
    }
} finally {
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
