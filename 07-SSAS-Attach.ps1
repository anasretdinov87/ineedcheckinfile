
$ErrorActionPreference = "Stop"

$ServerName = "localhost" # Укажи имя своего SSAS-сервера
$TargetRoot = "E:\mssql\OLAP\Data"

$ManifestPath = Get-ChildItem ".\SSAS_Migration\Migration_*.json" |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1 -ExpandProperty FullName

if (-not $ManifestPath) {
    throw "Migration manifest not found."
}

$Manifest = ConvertFrom-Json (Get-Content -LiteralPath $ManifestPath -Raw)

if ($Manifest -isnot [array]) {
    $Manifest = @($Manifest)
}

if ($Manifest.Count -ne 24) {
    throw "Expected 24 databases, found $($Manifest.Count)."
}

# AMO
$AmoPath = "$env:ProgramFiles\Microsoft SQL Server\120\SDK\Assemblies\Microsoft.AnalysisServices.dll"

if (!(Test-Path $AmoPath)) {
    $AmoPath = "${env:ProgramFiles(x86)}\Microsoft SQL Server\120\SDK\Assemblies\Microsoft.AnalysisServices.dll"
}

if (!(Test-Path $AmoPath)) {
    throw "AMO assembly not found."
}

Add-Type -Path $AmoPath

Write-Host "Databases to attach: $($Manifest.Count)"
Write-Host "Target: $TargetRoot"

$Confirm = Read-Host "Type ATTACH to continue"

if ($Confirm -cne "ATTACH") {
    throw "Operation cancelled."
}

$DetachPassword = Read-Host "Enter the Detach password" -AsSecureString

$Index = 0

foreach ($Item in $Manifest) {

    $Index++

    $FolderName = Split-Path $Item.SourceFolder -Leaf
    $TargetFolder = Join-Path $TargetRoot $FolderName

    Write-Host ""
    Write-Host "======================================"
    Write-Host "Database $Index of $($Manifest.Count)"
    Write-Host "Attaching: $($Item.DatabaseID)"
    Write-Host "Folder: $TargetFolder"

    if (!(Test-Path -LiteralPath $TargetFolder)) {
        throw "Target folder not found: $TargetFolder"
    }

    $Server = New-Object Microsoft.AnalysisServices.Server

    try {

        $Server.Connect($ServerName)

        $Existing = @(
            $Server.Databases |
                Where-Object { $_.ID -eq $Item.DatabaseID }
        )

        if ($Existing.Count -gt 0) {
            throw "Database is already attached: $($Item.DatabaseID)"
        }

        $Server.Attach(
            $TargetFolder,
            [Microsoft.AnalysisServices.ReadWriteMode]::ReadWrite,
            $DetachPassword
        )

        $Server.Disconnect()

        # Verify using a new connection
        $VerifyServer = New-Object Microsoft.AnalysisServices.Server

        try {

            $VerifyServer.Connect($ServerName)

            $Attached = @(
                $VerifyServer.Databases |
                    Where-Object { $_.ID -eq $Item.DatabaseID }
            ).Count -gt 0

            if (!$Attached) {
                throw "Database is not visible after Attach."
            }

        }
        finally {
            if ($VerifyServer.Connected) {
                $VerifyServer.Disconnect()
            }
        }

        Write-Host "ATTACH SUCCESS: $($Item.DatabaseID)" -ForegroundColor Green

    }
    catch {

        Write-Host "ATTACH FAILED: $($Item.DatabaseID)" -ForegroundColor Red
        Write-Host $_.Exception.Message

        throw
    }
    finally {

        if ($Server.Connected) {
            $Server.Disconnect()
        }
    }
}

Write-Host ""
Write-Host "All 24 databases successfully attached." -ForegroundColor Green
