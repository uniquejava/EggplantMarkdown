param([switch]$PrepareOnly)

$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..')
$previousHost = $env:PUB_HOSTED_URL
try {
    # Match the package source in pubspec.lock.
    if (!$env:PUB_HOSTED_URL) { $env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn' }
    # Windows PowerShell 5 treats redirected stderr (including warnings)
    # as errors. Check Flutter's own exit code for this command.
    $flutter = (Get-Command flutter.bat -CommandType Application).Source
    $ErrorActionPreference = 'Continue'
    $output = (& $flutter pub get 2>&1 | Out-String)
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -ne 0) {
        if ($output -notmatch 'requires symlink support') { throw $output }

        # Windows allows directory junctions without Developer Mode. Only
        # create missing entries inside Flutter's temporary plugin directory.
        $links = 'windows\flutter\ephemeral\.plugin_symlinks'
        $manifest = Get-Content .flutter-plugins-dependencies -Raw | ConvertFrom-Json
        foreach ($plugin in $manifest.plugins.windows) {
            $link = Join-Path $links $plugin.name
            if (!(Test-Path -LiteralPath $link)) {
                $target = (Get-Item -LiteralPath $plugin.path.Replace('\\', '\')).FullName
                New-Item -ItemType Junction -Path $link -Target $target | Out-Null
            }
        }
        & flutter.bat pub get --offline
        if ($LASTEXITCODE -ne 0) { throw 'Could not prepare Flutter plugins.' }
    }
    if (!$PrepareOnly) {
        & flutter.bat run -d windows --no-pub
        if ($LASTEXITCODE -ne 0) { throw 'Flutter run failed.' }
    }
} finally {
    $env:PUB_HOSTED_URL = $previousHost
    Pop-Location
}
