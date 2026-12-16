# Requires PowerShell 7. Always build into a fresh folder, never merge with the active server data.
[CmdletBinding()]
param(
    [string]$Client = 'I:\C60WOW\World of Warcraft',
    [string]$Classic = 'I:\git\mangos-classic',
    [string]$Destination = '',
    [ValidateRange(1,64)][int]$Threads = 24,
    [switch]$Build
)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath("$PSScriptRoot\..\..\..")
$portable = Test-Path -LiteralPath "$PSScriptRoot\MoveMapGenClassicV8.exe"
$Client = (Resolve-Path -LiteralPath $Client).Path
if (!(Test-Path -LiteralPath "$Client\Data\terrain.MPQ")) { throw 'Missing terrain.MPQ' }
if (!$Destination) {
    $parent = if ($portable) { Split-Path -Parent $PSScriptRoot } else { "$root\build" }
    $Destination = "$parent\classic-$(Get-Date -Format yyyyMMdd-HHmmss)"
}
if (Test-Path -LiteralPath $Destination) { throw "Use a new directory for each run. Already exists: $Destination" }
if ($Build) {
    if ($portable) { throw 'Use the source checkout to rebuild the executables' }
    $Classic = (Resolve-Path -LiteralPath $Classic).Path
    & cmake -S $root -B "$root\build\cm-v8" -G 'Visual Studio 17 2022' -A x64 '-DCMAKE_POLICY_VERSION_MINIMUM=3.5' -DBUILD_EXTRACTORS=ON -DENABLE_MAILSENDER=OFF "-DCMANGOS_CLASSIC_SOURCE=$Classic"
    if ($LASTEXITCODE) { throw 'CMake configure failed' }
    & cmake --build "$root\build\cm-v8" --config Release --target MapExtractor VMapExtractor VMapAssembler MoveMapGenerator --parallel 1 -- /nr:false
    if ($LASTEXITCODE) { throw 'Extractor build failed' }
}
$exe = "$root\bin\Release"
$generator = "$root\build\cm-v8\classic\Release\MoveMapGenClassicV8.exe"
$settings = "$root\contrib\mmap"
if ($portable) {
    $exe = $settings = $PSScriptRoot
    $generator = "$exe\MoveMapGenClassicV8.exe"
}
foreach ($tool in @("$exe\MapExtractor.exe","$exe\VMapExtractor.exe","$exe\VMapAssembler.exe",$generator)) {
    if (!(Test-Path -LiteralPath $tool)) { throw "Run with -Build first. Missing $tool" }
}
$dest = (New-Item -ItemType Directory -Path $Destination).FullName
function Invoke-ClassicStage([string]$log, [string]$program, [string[]]$arguments) {
    Write-Host "$(Get-Date -Format T) $program"
    & $program @arguments *> $log
    if ($LASTEXITCODE) { throw "Failed with code $LASTEXITCODE. See $dest\$log" }
}
Push-Location -LiteralPath $dest
try {
    Copy-Item "$settings\config.json","$settings\offmesh.txt" -Destination .
    if (!$portable) {
        # Narrow passages in Shadowfang, Blackfathom, Blackrock Depths and
        # Dire Maul. Keys are XXYY, including both sides of a grid boundary.
        $config = Get-Content -Raw config.json | ConvertFrom-Json -AsHashtable
        $narrow = [ordered]@{'33'='2732'; '48'='3132'; '230'=@('3230','3231'); '429'=@('3131','3132')}
        foreach ($map in $narrow.Keys) {
            if (!$config.Contains($map)) { $config[$map] = @{} }
            foreach ($tile in $narrow[$map]) {
                if (!$config[$map].Contains($tile)) { $config[$map][$tile] = @{} }
                $config[$map][$tile]['walkableRadius'] = 1
            }
        }
        $config | ConvertTo-Json -Depth 20 | Set-Content config.json -Encoding utf8NoBOM
    }
    Invoke-ClassicStage 'maps.log' "$exe\MapExtractor.exe" @('--silent','-e','1','-f','0','-h','1','-i',$Client)
    Invoke-ClassicStage 'vmap-extract.log' "$exe\VMapExtractor.exe" @('--silent','-l','-d',"$Client\Data")
    Invoke-ClassicStage 'vmap-assemble.log' "$exe\VMapAssembler.exe" @('--silent')
    Invoke-ClassicStage 'mmap.log' $generator @('--silent','--threads',"$Threads")
    if ((Get-ChildItem mmaps -Filter 'go*.mmtile').Count -ne 12) { throw 'Incomplete transport set' }
    Write-Host "Generated $dest. Run the offline checks before deployment."
} finally { Pop-Location }
