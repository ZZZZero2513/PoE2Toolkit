# Build both launchers from the same source, without starting duplicate hotkey handlers.
$ErrorActionPreference = 'Stop'
$rootDir = Split-Path -Parent $PSScriptRoot
$source = Join-Path $rootDir 'poe2-toolkit.ps1'
$version = (Select-String -LiteralPath $source -Pattern 'toolkitVersion = ''([0-9.]+)''').Matches.Groups[1].Value
if (!$version) { throw 'Missing toolkit version' }
$stage = Join-Path $rootDir ('.build-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $stage
$editions = [ordered]@{'PoE2Toolkit'='PoE2 Toolkit'; 'PoE2Toolkit-ZH'='PoE2 Toolkit ZH'}
$rollback = Join-Path $rootDir 'rollback'
$null = New-Item -ItemType Directory -Force -Path $rollback
. (Join-Path $PSScriptRoot 'english-source.ps1')
$english = Join-Path $stage 'english.ps1'
[IO.File]::WriteAllText($english,(Get-EnglishSource $source),[Text.Encoding]::UTF8)
$published = @()
try {
    foreach ($name in $editions.Keys) {
        $outFile = Join-Path $stage "$name.exe"
        $inputFile = if ($name -eq 'PoE2Toolkit') {$english} else {$source}
        Invoke-ps2exe -inputFile $inputFile -outputFile $outFile -noConsole -STA -title $editions[$name] -version "$version.0"
        icacls $outFile /setintegritylevel Medium
        if ($LASTEXITCODE -or (Get-Item $outFile).VersionInfo.FileVersion -ne "$version.0") {
            throw "Verification failed for $name"
        }
    }
    foreach ($name in $editions.Keys) {
        $dest = Join-Path $rootDir "$name.exe"
        $backup = $null
        if (Test-Path -LiteralPath $dest) {
            $previous = (Get-Item $dest).VersionInfo.FileVersion -replace '\.0$',''
            $backup = Join-Path $rollback "$name.$previous.bak"
            if (Test-Path -LiteralPath $backup) {
                $backup = Join-Path $rollback "$name.$previous.$(Get-Date -Format yyyyMMddHHmmssfff).bak"
            }
            Move-Item -LiteralPath $dest -Destination $backup
        }
        $published += @{Destination=$dest; Backup=$backup; Staged=(Join-Path $stage "$name.exe")}
        Move-Item -LiteralPath $published[-1].Staged -Destination $dest
    }
} catch {
    foreach ($item in $published) {
        if (Test-Path -LiteralPath $item.Destination) { Move-Item -LiteralPath $item.Destination -Destination $item.Staged }
        if ($item.Backup) { Move-Item -LiteralPath $item.Backup -Destination $item.Destination }
    }
    throw
}
Remove-Item -LiteralPath $english
Remove-Item -LiteralPath $stage
