param([string]$ClassicBuild = 'I:\git\mangos-classic\build-playerbots',
      [string]$Output = "$PSScriptRoot\..\..\..\build\classic-check")
$ErrorActionPreference = 'Stop'
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'MSVC x64 required' }
$dir = (New-Item -ItemType Directory -Force -Path $Output).FullName
function Get-ClassicSettings([string]$name) {
    $project = [xml](Get-Content -Raw "$ClassicBuild\src\$name\$name.vcxproj")
    $settings = $project.Project.ItemDefinitionGroup | Where-Object { $_.Condition -like "*'Release|x64'*" }
    if (!$settings) { throw "No Release x64 configuration for $name" }
    $settings
}
$cc = (Get-ClassicSettings game).ClCompile
$link = (Get-ClassicSettings mangosd).Link
$argsList = @('/nologo','/MD','/EHsc','/O2','/std:c++20','/bigobj','/Zc:__cplusplus','/utf-8')
foreach ($path in $cc.AdditionalIncludeDirectories.Split(';')) {
    if (Test-Path -LiteralPath $path -PathType Container) { $argsList += "/I$path" }
}
foreach ($match in [regex]::Matches($cc.AdditionalOptions, '/external:I "([^"]+)"')) {
    $argsList += '/I' + $match.Groups[1].Value
}
foreach ($definition in $cc.PreprocessorDefinitions.Split(';')) {
    if ($definition -match '^[A-Za-z_]\w*(=\d+)?$') { $argsList += "/D$definition" }
}
$argsList += @("$PSScriptRoot\ClassicCheck.cpp",'/Fe:ClassicCheck.exe','/link','/OPT:REF','/INCREMENTAL:NO')
foreach ($lib in $link.AdditionalDependencies.Split(';')) {
    if ($lib -like '*.lib') {
        if ($lib.StartsWith('..')) { $lib = [IO.Path]::GetFullPath("$ClassicBuild\src\mangosd\$lib") }
        $argsList += $lib
    }
}
& "$vs\Common7\Tools\Launch-VsDevShell.ps1" -Arch amd64 -HostArch amd64 -SkipAutomaticLocation
Push-Location $dir
try {
    & cl.exe @argsList
    if ($LASTEXITCODE) { throw "ClassicCheck build failed ($LASTEXITCODE)" }
} finally { Pop-Location }
