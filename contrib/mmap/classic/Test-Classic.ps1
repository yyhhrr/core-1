# Offline only. Run in the VMangos source tree with a matching CMaNGOS Release build.
param(
    [Parameter(Mandatory)][string]$Candidate,
    [string]$Baseline = 'I:\C60WOW\newcmangos\data',
    [string]$Classic = 'I:\git\mangos-classic',
    [string]$Python = 'python',
    [string]$Output = "$PSScriptRoot\..\..\..\build\check-$(Get-Date -Format yyyyMMdd-HHmmss)"
)
$ErrorActionPreference = 'Stop'
$baselinePath = (Resolve-Path -LiteralPath $Baseline).Path
$candidatePath = (Resolve-Path -LiteralPath $Candidate).Path
$build = (Resolve-Path -LiteralPath "$Classic\build-playerbots").Path
$sql = "$Classic\src\modules\PlayerBots\sql\world\classic\ai_playerbot_travel_nodes.sql"
$outDir = (New-Item -ItemType Directory -Path $Output).FullName
& "$PSScriptRoot\BuildCheck.ps1" -ClassicBuild $build -Output $outDir
$oldPath = $env:Path
Push-Location -LiteralPath $outDir
try {
    $env:Path = "$build\bin\x64_Release;$env:Path"
    & $Python -B "$PSScriptRoot\verify.py" $candidatePath manifest.json
    if ($LASTEXITCODE) { throw 'Candidate format or inventory check failed' }
    & $Python -B "$PSScriptRoot\routes.py" $sql routes.txt
    if ($LASTEXITCODE) { throw 'Playerbot route sampling failed' }
    foreach ($name in @('old','candidate')) {
        $path = if ($name -eq 'old') { $baselinePath } else { $candidatePath }
        & .\ClassicCheck.exe $path routes.txt "$name.csv" *> "$name.log"
        if ($LASTEXITCODE -or !(Select-String -Path "$name.log" -Pattern '^OK maps=43 ' -Quiet)) {
            throw "Classic loader failed. Check $outDir\$name.log"
        }
    }
    & $Python -B "$PSScriptRoot\compare.py" .
    if ($LASTEXITCODE) { throw 'Path comparison failed' }
    Write-Host "Reports in $outDir. Inspect changes.csv before deploying."
} finally {
    $env:Path = $oldPath
    Pop-Location
}
