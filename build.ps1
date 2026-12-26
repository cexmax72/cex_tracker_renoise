# Crea i pacchetti .xrnx in dist\ (zip con i file alla radice)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$dist = Join-Path $PSScriptRoot "dist"
New-Item -ItemType Directory -Force $dist | Out-Null

function New-ToolPackage($id, $files) {
    $staging = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid())
    New-Item -ItemType Directory $staging | Out-Null
    Copy-Item -Recurse $files $staging
    $out = Join-Path $dist "$id.xrnx"
    if (Test-Path $out) { Remove-Item $out }
    # voce per voce: CreateFromDirectory scrive i percorsi con \ invece di /
    $zip = [IO.Compression.ZipFile]::Open($out, "Create")
    Get-ChildItem -Recurse -File $staging | ForEach-Object {
        $entry = $_.FullName.Substring($staging.Length + 1).Replace("\", "/")
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $entry) | Out-Null
    }
    $zip.Dispose()
    Remove-Item -Recurse $staging
    Write-Output $out
}

New-ToolPackage "com.xtracker.GeneratorePattern" "$PSScriptRoot\generatore-pattern\src\*"
# Il ponte usa lo stesso motore generativo
New-ToolPackage "com.xtracker.PonteClaude" @("$PSScriptRoot\ponte-claude\tool\*",
    "$PSScriptRoot\generatore-pattern\src\engine.lua")
New-ToolPackage "com.xtracker.CDP" "$PSScriptRoot\cdp-renoise\src\*"
New-ToolPackage "com.xtracker.PhraseScript" "$PSScriptRoot\phrase-script\src\*"
