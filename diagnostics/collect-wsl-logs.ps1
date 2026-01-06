#Requires -RunAsAdministrator

[CmdletBinding()]
Param (
    $LogProfile = $null,
    [switch]$Dump = $false,
    [switch]$RestartWslReproMode = $false
   )

Set-StrictMode -Version Latest

function Collect-WindowsNetworkState
{
    param([string]$ReproStep)

    $folder = $script:folder

    Get-NetAdapter | Format-List * | Out-File -FilePath "$folder/Get-NetAdapter_$ReproStep.log" -Append
    Get-NetIPConfiguration -All -Detailed | Out-File -FilePath "$folder/Get-NetIPConfiguration_$ReproStep.log" -Append
    Get-NetRoute | Format-Table -AutoSize | Out-File -FilePath "$folder/Get-NetRoute_$ReproStep.log" -Append

    # Firewall rules. These cmdlet are not present on some OS versions (e.g. Windows 10 rs5) - use try/catch
    try
    {
        Get-NetFirewallHyperVVMCreator | Out-File -FilePath "$folder/Get-NetFirewallHyperVVMCreator_$ReproStep.log" -Append
    }
    catch {}

    try
    {
        Get-NetFirewallHyperVVMSetting | Out-File -FilePath "$folder/Get-NetFirewallHyperVVMSetting_$ReproStep.log" -Append
    }
    catch {}

    try
    {
        Get-NetFirewallProfile | Out-File -FilePath "$folder/Get-NetFirewallProfile_$ReproStep.log" -Append
    }
    catch {}

    try
    {
        Get-NetFirewallRule | Select-Object -Property DisplayName,@{Name='Profile';Expression={($PSItem | Get-NetFirewallProfile).Name}},Enabled,Direction,Action | Sort-Object -Property DisplayName,Profile | Format-Table -AutoSize | Out-File -FilePath "$folder/Get-NetFirewallRule_$ReproStep.log" -Append
    }
    catch {}

    try
    {
        & hnsdiag.exe list all 2>&1 > $folder/hnsdiag_"$ReproStep".log
    }
    catch {}

    try
    {
        $ports = & vfpctrl.exe /list-vmswitch-port
        foreach($port in $ports)
        {
            & vfpctrl.exe /port $port.PortName /get-port-state 2>&1 > "$folder/vfp-port-$($port.PortName)-get-port-state_$ReproStep.log"
            & vfpctrl.exe /port $port.PortName /list-rule 2>&1 > "$folder/vfp-port-$($port.PortName)-list-rule_$ReproStep.log"
        }
    }
    catch {}

    try
    {
        & vfpctrl.exe /list-vmswitch-port 2>&1 > $folder/vfpctrl_list_vmswitch_port_"$ReproStep".log
    }
    catch {}

    try
    {
        Get-VMSwitch | select Name,Id,SwitchType | Out-File -FilePath "$folder/Get-VMSwitch_$ReproStep.log" -Append
    }
    catch {}

    try
    {
        Get-NetUdpEndpoint | Out-File -FilePath "$folder/Get-NetUdpEndpoint_$ReproStep.log" -Append
    }
    catch {}
}

$folder = "WslLogs-" + (Get-Date -Format "yyyy-MM-dd_HH-mm-ss")
mkdir -p $folder | Out-Null

# Detect super user if networking mode
$superUser = $null
$networkingBashScript = $null
if ($LogProfile -eq "networking")
{
    # Actually it's not definite that the super user is named "root". Instead, a user with uid=0 is what we are looking for. See #11693.
    $superUser = & wsl.exe -- id -nu 0  # user name of the super user.
}

if ($LogProfile -eq $null -Or ![System.IO.File]::Exists($LogProfile))
{
    $profileName = "WSL"
    if ($LogProfile -eq "networking")
    {
        $profileName = "WSL-Networking"
    }
    elseif ($LogProfile -eq "storage")
    {
        $profileName = "WSL-Storage"
    }
    elseif ($LogProfile -eq "hvsocket")
    {
        $profileName = "WSL-HvSocket"
    }
    elseif ($LogProfile -ne $null)
    {
        Write-Error "Unknown log profile: $LogProfile"
        exit 1
    }

    $LogProfile = "$folder/wsl.wprp"
    try {
        Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/microsoft/WSL/master/diagnostics/wsl.wprp" -OutFile $LogProfile
    }
    catch {
        throw
    }
}

# Copy/Download networking.sh if in networking mode
if ($LogProfile -eq "networking")
{
    $networkingBashScript = "$folder/networking.sh"
    if (Test-Path "$PSScriptRoot/networking.sh")
    {
        Copy-Item "$PSScriptRoot/networking.sh" $networkingBashScript
    }
    else
    {
        Write-Host -ForegroundColor Yellow "networking.sh not found in the current directory. Downloading it from GitHub."
        Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/microsoft/WSL/master/diagnostics/networking.sh" -OutFile $networkingBashScript
    }
}

reg.exe export HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Lxss $folder/HKCU.txt 2>&1 | Out-Null
reg.exe export HKEY_LOCAL_MACHINE\Software\Microsoft\Windows\CurrentVersion\Lxss $folder/HKLM.txt 2>&1 | Out-Null
reg.exe export HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\P9NP $folder/P9NP.txt 2>&1 | Out-Null
reg.exe export HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\WinSock2 $folder/Winsock2.txt 2>&1 | Out-Null
reg.exe export "HKEY_CLASSES_ROOT\CLSID\{e66b0f30-e7b4-4f8c-acfd-d100c46c6278}" $folder/wslsupport-proxy.txt 2>&1 | Out-Null
reg.exe export "HKEY_CLASSES_ROOT\CLSID\{a9b7a1b9-0671-405c-95f1-e0612cb4ce7e}" $folder/wslsupport-impl.txt 2>&1 | Out-Null
Get-ItemProperty -Path "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion" > $folder/windows-version.txt

Get-Service wslservice -ErrorAction Ignore | Format-list * -Force  > $folder/wslservice.txt

$wslconfig = "$env:USERPROFILE/.wslconfig"
if (Test-Path $wslconfig)
{
    Copy-Item $wslconfig $folder | Out-Null
}

Copy-Item "C:\Windows\temp\wsl-install-log.txt" $folder -ErrorAction ignore

get-appxpackage MicrosoftCorporationII.WindowsSubsystemforLinux -ErrorAction Ignore > $folder/appxpackage.txt
get-acl "C:\ProgramData\Microsoft\Windows\WindowsApps" -ErrorAction Ignore | Format-List > $folder/acl.txt
Get-WindowsOptionalFeature -Online > $folder/optional-components.txt
bcdedit.exe > $folder/bcdedit.txt

$uninstallLogs = "$env:TEMP/wsl-uninstall-logs.txt"
if (Test-Path $uninstallLogs)
{
    Copy-Item $uninstallLogs $folder | Out-Null
}

$wprOutputLog = "$folder/wpr.txt"

# Collect Linux & Windows network state before repro if in networking mode
if ($LogProfile -eq "networking")
{
    & wsl.exe -u $superUser -e $networkingBashScript 2>&1 > $folder/linux_network_configuration_before.log
    Collect-WindowsNetworkState "before_repro"

    if ($RestartWslReproMode)
    {
        # The WSL HNS network is created once per boot. Resetting it to collect network creation logs.
        # Note: The below HNS command applies only to WSL in NAT mode
        Get-HnsNetwork | Where-Object {$_.Name -eq 'WSL' -Or $_.Name -eq 'WSL (Hyper-V firewall)'} | Remove-HnsNetwork

        # Stop WSL.
        net.exe stop WslService
        if(-not $?)
        {
            net.exe stop LxssManager
        }
    }
}

# Use appropriate profile name based on selection
if (-not (Test-Path variable:profileName)) {
    $profileName = "WSL"
}

wpr.exe -start $LogProfile!$profileName -filemode 2>&1 >> $wprOutputLog
if ($LastExitCode -Ne 0)
{
    Write-Host -ForegroundColor Yellow "Log collection failed to start (exit code: $LastExitCode), trying to reset it."
    wpr.exe -cancel 2>&1 >> $wprOutputLog

    wpr.exe -start $LogProfile!$profileName -filemode 2>&1 >> $wprOutputLog
    if ($LastExitCode -Ne 0)
    {
        Write-Host -ForegroundColor Red "Couldn't start log collection (exitCode: $LastExitCode)"
    }
}

# Start packet capture and tcpdump if in networking mode
$tcpdumpProcess = $null
if ($LogProfile -eq "networking")
{
    # Start packet capture using pktmon
    pktmon start -c --flags 0x1A --file-name "$folder/pktmon.etl" | out-null

    # Start WFP capture
    netsh wfp capture start file="$folder/wfpdiag.cab"

    # Start tcpdump. Using a try/catch as tcpdump might not be installed
    try
    {
        $tcpdumpProcess = Start-Process wsl.exe -ArgumentList "-u $superUser tcpdump -n -i any -e -vvv > $folder/tcpdump.log" -PassThru
    }
    catch {}
}

try
{
    Write-Host -NoNewLine "Log collection is running. Please "
    Write-Host -NoNewLine -ForegroundColor Red "reproduce the problem "
    Write-Host -NoNewLine "and once done press any key to save the logs."

    $KeysToIgnore =
          16,  # Shift (left or right)
          17,  # Ctrl (left or right)
          18,  # Alt (left or right)
          20,  # Caps lock
          91,  # Windows key (left)
          92,  # Windows key (right)
          93,  # Menu key
          144, # Num lock
          145, # Scroll lock
          166, # Back
          167, # Forward
          168, # Refresh
          169, # Stop
          170, # Search
          171, # Favorites
          172, # Start/Home
          173, # Mute
          174, # Volume Down
          175, # Volume Up
          176, # Next Track
          177, # Previous Track
          178, # Stop Media
          179, # Play
          180, # Mail
          181, # Select Media
          182, # Application 1
          183  # Application 2

    $Key = $null
    while ($Key -Eq $null -Or $Key.VirtualKeyCode -Eq $null -Or $KeysToIgnore -Contains $Key.VirtualKeyCode)
    {
        if ([console]::KeyAvailable)
        {
            $Key = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
        }
        else
        {
            Start-Sleep -Seconds 1
        }
    }

    Write-Host "`nSaving logs..."
}
finally
{
    # Stop networking captures if running
    if ($LogProfile -eq "networking")
    {
        try
        {
            wsl.exe -u $superUser killall tcpdump
            if ($tcpdumpProcess -ne $null)
            {
                Wait-Process -InputObject $tcpdumpProcess -Timeout 10
            }
        }
        catch {}

        netsh wfp capture stop
        pktmon stop | out-null
    }

    wpr.exe -stop $folder/logs.etl 2>&1 >> $wprOutputLog
}

# Collect Linux & Windows network state after repro if in networking mode
if ($LogProfile -eq "networking")
{
    & wsl.exe -u $superUser -e $networkingBashScript 2>&1 > $folder/linux_network_configuration_after.log
    Collect-WindowsNetworkState "after_repro"

    try
    {
        # Collect HNS events from past 24 hours
        $events = Get-WinEvent -ProviderName Microsoft-Windows-Host-Network-Service | Where-Object { $_.TimeCreated -ge ((Get-Date) - (New-TimeSpan -Day 1)) }
        ($events | ForEach-Object { '{0},{1},{2},{3}' -f $_.TimeCreated, $_.Id, $_.LevelDisplayName, $_.Message }) -join [environment]::NewLine | Out-File -FilePath "$folder/hns_events.log" -Append
    }
    catch {}

    # Collect the old Tcpip6 registry values - as they can break WSL if DisabledComponents is set to 0xff
    # see https://learn.microsoft.com/en-us/troubleshoot/windows-server/networking/configure-ipv6-in-windows
    try
    {
        Get-Item HKLM:SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters | Out-File -FilePath "$folder/tcpip6_parameters.log" -Append
    }
    catch {}

    # Collect the setup and NetSetup log files
    $netSetupPath = "$env:WINDIR/logs/netsetup"
    if (Test-Path $netSetupPath)
    {
        Copy-Item $netSetupPath/* $folder
    }

    $setupApiPath = "$env:WINDIR/inf/setupapi.dev.log"
    if (Test-Path $setupApiPath)
    {
        Copy-Item $setupApiPath $folder
    }

    Remove-Item $networkingBashScript
}

if ($Dump)
{
    $Assembly = [PSObject].Assembly.GetType('System.Management.Automation.WindowsErrorReporting')
    $DumpMethod = $Assembly.GetNestedType('NativeMethods', 'NonPublic').GetMethod('MiniDumpWriteDump', [Reflection.BindingFlags] 'NonPublic, Static')

    $dumpFolder = Join-Path (Resolve-Path "$folder") dumps
    New-Item -ItemType "directory" -Path "$dumpFolder"

    $executables = "wsl", "wslservice", "wslhost", "msrdc", "dllhost"
    foreach($process in Get-Process | Where-Object { $executables -contains $_.ProcessName})
    {
        $dumpFile =  "$dumpFolder/$($process.ProcessName).$($process.Id).dmp"
        Write-Host "Writing $($dumpFile)"

        $OutputFile = New-Object IO.FileStream($dumpFile, [IO.FileMode]::Create)

        $Result = $DumpMethod.Invoke($null, @($process.Handle,
                                              $process.id,
                                              $OutputFile.SafeFileHandle,
                                              [UInt32] 2,
                                              [IntPtr]::Zero,
                                              [IntPtr]::Zero,
                                              [IntPtr]::Zero))

        $OutputFile.Close()
        if (-not $Result)
        {
            Write-Host "Failed to write dump for: $($dumpFile)"
        }
    }
}

$logArchive = "$(Resolve-Path $folder).zip"
Compress-Archive -Path $folder -DestinationPath $logArchive
Remove-Item $folder -Recurse

Write-Host -ForegroundColor Green "Logs saved in: $logArchive. Please attach that file to the GitHub issue."
