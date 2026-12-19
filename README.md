# MonsterDriverDownloader

A PowerShell script that downloads every driver listed on a [Monster Notebook](https://support.monsternotebook.com/) support page using Internet Download Manager, then unpacks them into neatly numbered folders.

- Folders follow the order on the website and are named after each driver's description, without the model name.
- Zip packages are unpacked automatically.
- For the Nvidia graphics driver, the current Nvidia App installer (x64) is downloaded from nvidia.com instead of Monster's older package.
- Safe to re-run: drivers whose folders already exist are skipped.

The script only downloads and unpacks. It does not install any drivers.

## Requirements

- Windows 10 or 11 with Windows PowerShell 5.1 (included with Windows)
- [Internet Download Manager](https://www.internetdownloadmanager.com/)
- Enough free disk space; a full set can take several GB

## Usage

The default page is for the **Abra A5 V20.4** (Turkish site). For another model, open its "drivers and downloads" page on the support site and pass the address with `-Url`.

```powershell
# Show what would be downloaded, without downloading
.\Get-MonsterDrivers.ps1 -ListOnly

# Download everything next to the script
.\Get-MonsterDrivers.ps1

# Download only items 1 and 3
.\Get-MonsterDrivers.ps1 -Only 1,3

# Another model, into another folder
.\Get-MonsterDrivers.ps1 -Url '<drivers page address>' -Destination 'D:\Drivers'
```

If Windows blocks the script, run it like this:

```powershell
powershell -ExecutionPolicy Bypass -File .\Get-MonsterDrivers.ps1
```

## Options

| Option | Default | Description |
| --- | --- | --- |
| `-Url` | Abra A5 V20.4 page | Support page to read the driver list from |
| `-Destination` | The script's folder | Where the driver folders are created |
| `-Only` | All items | Item numbers to download, e.g. `1,3` |
| `-MaxParallel` | `20` | Maximum number of drivers handed to IDM at once |
| `-StallMinutes` | `60` | Minutes to wait for each driver before reporting it as failed |
| `-KeepArchives` | Off | Also keep the original zip files |
| `-ListOnly` | Off | Print the list and exit |

## Good to know

- Files are downloaded to a temporary `_downloading` folder first, so a numbered folder is always complete.
- If some items fail, run the script again to retry them.
- IDM's progress windows are hidden during the run, and your previous setting is restored afterwards.
- To download a driver again, delete its folder and re-run the script.
- The script reads the website's internal page data, so a redesign of the site may break it.

## Disclaimer

This is an unofficial tool, not affiliated with Monster Notebook, Nvidia or Internet Download Manager. No drivers are included in this repository; they are downloaded from their vendors and remain subject to their own licenses.
