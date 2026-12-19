<#
Downloads every driver listed on a Monster Notebook support page with Internet
Download Manager, into folders numbered in website order and named after each
item's description ("Aciklama") without the model name. Zip files are unpacked into their folder.
For the Nvidia graphics driver, the current Nvidia App installer (x64) is downloaded from
nvidia.com instead of Monster's older driver package.

  .\Get-MonsterDrivers.ps1                 download everything next to this script
  .\Get-MonsterDrivers.ps1 -ListOnly       only show what would be downloaded
  .\Get-MonsterDrivers.ps1 -Only 1,3       only these item numbers
  .\Get-MonsterDrivers.ps1 -KeepArchives   also keep the original zip files

Safe to re-run: folders that already exist are skipped.
(This file is deliberately ASCII-only so Windows PowerShell 5.1 reads it correctly.)
#>
[CmdletBinding()]
param(
    [string]$Url = 'https://support.monsternotebook.com/tr/product/abra-a5-v204-156-oyun-bilgisayari/drivers-and-downloads/',
    [string]$Destination,
    [string[]]$Only,
    [int]$MaxParallel = 20,
    [int]$StallMinutes = 60,
    [switch]$KeepArchives,
    [switch]$ListOnly
)

$ErrorActionPreference = 'Stop'
# Not a parameter default: PowerShell 5.1 leaves $PSScriptRoot empty there when run with -File.
if (-not $Destination) { $Destination = $PSScriptRoot }
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Get-DriverList([string]$PageUrl) {
    $response = Invoke-WebRequest -Uri $PageUrl -UseBasicParsing -UserAgent 'Mozilla/5.0'
    $html = [Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray())

    # The page (Next.js) carries its data as JSON string chunks; join and decode them.
    $data = New-Object Text.StringBuilder
    foreach ($m in [regex]::Matches($html, 'self\.__next_f\.push\(\[1,("(?:[^"\\]|\\.)*")\]\)')) {
        [void]$data.Append((ConvertFrom-Json ('[' + $m.Groups[1].Value + ']'))[0])
    }

    $str = '"((?:[^"\\]|\\.)*)"'
    $pattern = '"file":\{"_id":(?:(?!"file":\{).)*?"location":' + $str +
               '(?:(?!"file":\{).)*?"size":(\d+),"fileName":' + $str +
               '(?:(?!"file":\{).)*?"description":' + $str + ',"version":'
    $number = 0
    $items = foreach ($m in [regex]::Matches($data.ToString(), $pattern, 'Singleline')) {
        $number++
        $text = foreach ($g in 1, 3, 4) { (ConvertFrom-Json ('["' + $m.Groups[$g].Value + '"]'))[0] }
        $name = ($text[2] -replace '[<>:"/\\|?*\x00-\x1f]', '-' -replace '\s+', ' ').Trim(' .'.ToCharArray())
        # Drop the model name at the end, e.g. " - A5 V20.4".
        $name = $name -replace '\s*-\s*[a-z]+\s?\d+\s+V\s?\d+(\.\d+)*$', ''
        [pscustomobject]@{
            Number = $number
            Folder = '{0:00} - {1}' -f $number, $name
            Size   = [long]$m.Groups[2].Value
            File   = $text[1] -replace '[<>:"/\\|?*\x00-\x1f]', '-'
            Url    = $text[0] -replace ' ', '%20'
        }
    }

    # Cross-check against the description labels actually shown on the page.
    $label = 'A' + [char]0xE7 + [char]0x131 + 'klama'
    $shown = [regex]::Matches($html, '>\s*' + $label + '\s*<').Count
    if (-not $items) { throw 'No drivers found; the website layout has probably changed.' }
    if ($shown -ne @($items).Count) {
        Write-Warning "The page shows $shown items but $(@($items).Count) were parsed; check the list."
    }
    $items
}

function Set-NvidiaApp($Item) {
    # Point the item at the current Nvidia App installer for normal (x64, not ARM) Windows.
    $page = 'https://www.nvidia.com/en-us/software/nvidia-app/'
    $html = (Invoke-WebRequest -Uri $page -UseBasicParsing -UserAgent 'Mozilla/5.0').Content
    $link = [regex]::Match($html, 'https://[a-z0-9.-]+\.nvidia\.com/[^"\s<>]*/(NVIDIA_app_v[\d.]+_x64\.exe)', 'IgnoreCase')
    if (-not $link.Success) { throw "No Nvidia App x64 installer link found on $page; the page has probably changed." }
    $head = Invoke-WebRequest -Uri $link.Value -Method Head -UseBasicParsing -UserAgent 'Mozilla/5.0'
    $Item.Url = $link.Value
    $Item.File = $link.Groups[1].Value
    $Item.Size = [long]@($head.Headers['Content-Length'])[0]
}

function Test-Complete($Item) {
    # Complete = the expected size, and IDM no longer has the file open.
    $file = Get-Item -LiteralPath $Item.Download -ErrorAction SilentlyContinue
    if (-not $file -or $file.Length -ne $Item.Size) { return $false }
    try { [IO.File]::Open($file.FullName, 'Open', 'Read', 'None').Dispose(); $true } catch { $false }
}

function Install-Item($Item) {
    # Build in a staging folder, then rename, so a final folder is always complete.
    $stage = Join-Path $Item.Work 'content'
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    [void](New-Item -ItemType Directory -Path $stage)

    if ([IO.Path]::GetExtension($Item.File) -eq '.zip') {
        & "$env:SystemRoot\System32\tar.exe" -xf $Item.Download -C $stage
        if ($LASTEXITCODE -ne 0) { throw "Could not unzip $($Item.Download)" }
        # Some packages hold another zip beside their files. Only the top level is
        # unpacked: archives deeper inside belong to the installers that use them.
        foreach ($zip in @(Get-ChildItem -LiteralPath $stage -File | Where-Object { $_.Extension -eq '.zip' })) {
            $sub = Join-Path $stage $zip.BaseName
            [void](New-Item -ItemType Directory -Path $sub -Force)
            & "$env:SystemRoot\System32\tar.exe" -xf $zip.FullName -C $sub
            if ($LASTEXITCODE -ne 0) { throw "Could not unzip $($zip.FullName)" }
            if (-not $KeepArchives) { Remove-Item -LiteralPath $zip.FullName -Force }
        }
        if ($KeepArchives) { Move-Item -LiteralPath $Item.Download -Destination $stage }
    } else {
        Move-Item -LiteralPath $Item.Download -Destination $stage
    }
    Move-Item -LiteralPath $stage -Destination $Item.Target
    Remove-Item -LiteralPath $Item.Work -Recurse -Force
}

$items = @(Get-DriverList $Url)
if ($Only) {
    # Strings, because "powershell -File ... -Only 1,3" arrives as the single text "1,3".
    $wanted = @($Only -split '[,\s]+' | Where-Object { $_ } | ForEach-Object { [int]$_ })
    $items = @($items | Where-Object { $wanted -contains $_.Number })
    if (-not $items) { throw "No items match -Only $($Only -join ',')" }
}
$nvidia = @($items | Where-Object { $_.Folder -match '^\d+ - Nvidia Ekran Kart' })
foreach ($item in $nvidia) { Set-NvidiaApp $item }
if (-not $Only -and -not $nvidia) { Write-Warning 'The Nvidia graphics driver was not found in the list, so the Nvidia App was not added.' }
$items | Format-Table Number, Folder, File, @{ n = 'MB'; e = { '{0:N1}' -f ($_.Size / 1MB) }; a = 'Right' } -AutoSize | Out-String -Width 200 | Write-Host
if ($ListOnly) { return }

$idm = (Get-ItemProperty 'HKCU:\Software\DownloadManager' -ErrorAction SilentlyContinue).ExePath
if (-not $idm -or -not (Test-Path -LiteralPath $idm)) { $idm = "${env:ProgramFiles(x86)}\Internet Download Manager\IDMan.exe" }
if (-not (Test-Path -LiteralPath $idm)) { throw 'Internet Download Manager was not found.' }

[void](New-Item -ItemType Directory -Path $Destination -Force)
$Destination = (Resolve-Path -LiteralPath $Destination).ProviderPath
$workRoot = Join-Path $Destination '_downloading'

$waiting = New-Object Collections.Queue
foreach ($item in $items) {
    $work = Join-Path $workRoot ('{0:00}' -f $item.Number)
    $item | Add-Member Target (Join-Path $Destination $item.Folder)
    $item | Add-Member Work $work
    $item | Add-Member Download (Join-Path $work $item.File)
    if (Test-Path -LiteralPath $item.Target) { Write-Host "Skipping, already there: $($item.Folder)" }
    else { $waiting.Enqueue($item) }
}

$failed = @()
$active = @()

# Hide IDM's progress windows during this run only; 2 = don't show.
# The previous setting is put back at the end, also after an error or Ctrl+C.
$idmKey = 'HKCU:\Software\DownloadManager'
$idmSetting = 'PrgrDlgVisiblity'    # spelled this way by IDM
$previous = (Get-ItemProperty $idmKey -ErrorAction SilentlyContinue).$idmSetting
try {
if ($waiting.Count) { Set-ItemProperty $idmKey $idmSetting 2 -Type DWord }
while ($waiting.Count -or $active.Count) {
    while ($waiting.Count -and $active.Count -lt $MaxParallel) {
        $item = $waiting.Dequeue()
        [void](New-Item -ItemType Directory -Path $item.Work -Force)
        if (-not (Test-Complete $item)) {
            # A wrong-sized leftover would make IDM save under a different name.
            if (Test-Path -LiteralPath $item.Download) { Remove-Item -LiteralPath $item.Download -Force }
            Write-Host "Downloading: $($item.Folder)"
            # /n = no questions. IDM hands the job to its running instance.
            Start-Process -FilePath $idm -ArgumentList ('/d "{0}" /p "{1}" /f "{2}" /n' -f $item.Url, $item.Work, $item.File)
            Start-Sleep -Seconds 2
        }
        $item | Add-Member Deadline (Get-Date).AddMinutes($StallMinutes)
        $active += $item
    }

    $still = @()
    foreach ($item in $active) {
        if (Test-Complete $item) {
            try { Install-Item $item; Write-Host "Done:        $($item.Folder)" -ForegroundColor Green }
            catch { Write-Warning "$($item.Folder): $_"; $failed += $item }
        } elseif ((Get-Date) -gt $item.Deadline) {
            Write-Warning "$($item.Folder): not finished after $StallMinutes minutes; check IDM."
            $failed += $item
        } else { $still += $item }
    }
    $active = $still
    if ($active.Count) { Start-Sleep -Seconds 1 }
}
} finally {
    if ($null -eq $previous) { Remove-ItemProperty $idmKey $idmSetting -ErrorAction SilentlyContinue }
    else { Set-ItemProperty $idmKey $idmSetting $previous -Type DWord }
}

if ((Test-Path -LiteralPath $workRoot) -and -not (Get-ChildItem -LiteralPath $workRoot -Force)) { Remove-Item -LiteralPath $workRoot }
if ($failed) {
    Write-Warning "$($failed.Count) item(s) failed. Run the script again to retry them."
    exit 1
}
Write-Host "All finished: $Destination" -ForegroundColor Green
