param([string]$ProjectPath = "workspace/ZyroFlow")
$ErrorActionPreference = "Stop"
$encodedPath = "zyroflow-smart-enhancements.patch.gz.b64"
if (!(Test-Path $encodedPath)) { throw "Smart enhancement patch archive is missing." }
$encoded = [IO.File]::ReadAllText($encodedPath).Trim()
$compressed = [Convert]::FromBase64String($encoded)
$input = [IO.MemoryStream]::new($compressed)
$gzip = [IO.Compression.GzipStream]::new($input, [IO.Compression.CompressionMode]::Decompress)
$output = [IO.MemoryStream]::new()
$gzip.CopyTo($output)
$gzip.Dispose()
$input.Dispose()
$patchPath = Join-Path $env:RUNNER_TEMP "zyroflow-smart-enhancements.patch"
[IO.File]::WriteAllBytes($patchPath, $output.ToArray())
$output.Dispose()
git apply --check --whitespace=nowarn --directory=$ProjectPath $patchPath
if ($LASTEXITCODE -ne 0) { throw "Smart enhancement patch check failed." }
git apply --whitespace=nowarn --directory=$ProjectPath $patchPath
if ($LASTEXITCODE -ne 0) { throw "Smart enhancement patch failed." }
Write-Host "Applied safe app preferences, API health, autosave, page motion speed and navigation sound."