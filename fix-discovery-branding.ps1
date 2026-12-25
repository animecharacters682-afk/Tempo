param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path $ProjectPath).Path

function Read-Utf8([string]$Path) {
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}
function Write-Utf8([string]$Path, [string]$Value) {
    [System.IO.File]::WriteAllText($Path, $Value, [System.Text.UTF8Encoding]::new($false))
}

# Show bundled starter macros as the ZyroFlow example pack, not as verified creator accounts.
# The upstream code/source attribution remains in LICENSE and the project notices.
$directoryPath = Join-Path $root "assets/directory.json"
$directory = Read-Utf8 $directoryPath | ConvertFrom-Json -AsHashtable
foreach ($macro in $directory) {
    if ($macro.author -eq "Lore") {
        $macro.author = "ZyroFlow"
        $macro.verified = $false
    }
}
Write-Utf8 $directoryPath (ConvertTo-Json -InputObject @($directory) -Depth 50)

$src = Join-Path $root "src"
Get-ChildItem -Path $src -Filter "*.rs" -Recurse -File | ForEach-Object {
    $path = $_.FullName
    $text = Read-Utf8 $path
    if ($path -match "[\\/]widgets\.rs$") {
        $text = $text.Replace("rather than bundling Lore's original font asset.", "rather than bundling the upstream application's font asset.")
    }
    $text = [regex]::Replace($text, "\bLore\b", "ZyroFlow")
    $text = $text.Replace(".lore", ".zyroflow")
    $text = $text.Replace('&["lore"]', '&["zyroflow"]')

    if ($path -match "[\\/]filetype\.rs$") {
        $text = $text.Replace("lore open", "zyroflow open")
        $text = $text.Replace("lore.ico", "zyroflow.ico")
        $text = $text.Replace("lore.png", "zyroflow.png")
        $text = $text.Replace("application/x-lore", "application/x-zyroflow")
        $text = $text.Replace("lore-macro", "zyroflow-macro")
        $text = $text.Replace("four keys under", "five keys under")
        $text = $text.Replace("lore-filetype", "zyroflow-filetype")
        $text = $text.Replace("application-x-lore", "application-x-zyroflow")
        $text = $text.Replace("dev.pirxcy.lore", "app.zyrorbx.zyroflow")
        $text = $text.Replace("could not register .zyroflow files with Windows", "could not register ZyroFlow macro files with Windows")
        $text = $text.Replace('["lore"]', '["zyroflow","lore"]')
        $text = $text.Replace('<glob pattern=\"*.zyroflow\"/>', '<glob pattern=\"*.zyroflow\"/><glob pattern=\"*.lore\"/>')
        $text = $text.Replace('(r"Software\Classes\.zyroflow", "ZyroFlow.macro"),', '(r"Software\Classes\.zyroflow", "ZyroFlow.macro"),' + [string][char]10 + '        (r"Software\Classes\.lore", "ZyroFlow.macro"),')
    }

    if ($path -match "[\\/]main\.rs$") {
        $text = $text.Replace('ends_with(".zyroflow") =>', 'ends_with(".zyroflow") || file.to_lowercase().ends_with(".lore") =>')
    }

    if ($path -match "[\\/]instance\.rs$") {
        $text = $text.Replace('b"lore show', 'b"zyroflow show')
        $text = $text.Replace('b"lore shown', 'b"zyroflow shown')
    }

    Write-Utf8 $path $text
}

# Keep the full translation set aligned with the renamed product wording and default file extension.
$langDir = Join-Path $root "assets/lang"
Get-ChildItem -Path $langDir -Filter "*.json" -File | ForEach-Object {
    $text = Read-Utf8 $_.FullName
    $text = [regex]::Replace($text, "\bLore\b", "ZyroFlow")
    $text = $text.Replace(".lore", ".zyroflow")
    Write-Utf8 $_.FullName $text
}

# Public product documentation uses ZyroFlow's own file extension while retaining legacy import support.
$readmePath = Join-Path $root "README.md"
$readme = Read-Utf8 $readmePath
$readme = $readme.Replace(
    "The included built-in macro examples retain Lore as their source attribution.",
    "The built-in sample pack is displayed as ZyroFlow examples; its upstream origin remains credited in the source notices."
)
$bt = [char]96
$oldCompat = "Macro file compatibility: " + $bt + ".lore" + $bt + " remains the exchange extension so existing Lore macro files can be opened and shared. It does not mean the product is named Lore."
$newCompat = "Macro files: " + $bt + ".zyroflow" + $bt + " is the default share format. Older " + $bt + ".lore" + $bt + " files remain readable for compatibility with existing macro files."
$readme = $readme.Replace($oldCompat, $newCompat)
if (!$readme.Contains("1229435501367267380")) {
    $readme += [string][char]10 + "## Discovery ownership" + [string][char]10 + [string][char]10 +
        "The ZyroFlow API owner/admin Discord ID is configured as 1229435501367267380 in the API's ZYROFLOW_ADMIN_DISCORD_IDS setting. Published macros use the verified Discord identity returned by the API session; the desktop client does not spoof a creator ID." + [string][char]10
}
Write-Utf8 $readmePath $readme

$notesPath = Join-Path $root "BUILD-NOTES.txt"
if (Test-Path $notesPath) {
    $notes = Read-Utf8 $notesPath
    $oldNote = "Kept the " + $bt + ".lore" + $bt + " file extension for macro compatibility."
    $newNote = "Changed the default share extension to " + $bt + ".zyroflow" + $bt + "; older " + $bt + ".lore" + $bt + " files remain readable for compatibility."
    $notes = $notes.Replace($oldNote, $newNote)
    Write-Utf8 $notesPath $notes
}

Write-Host "Applied ZyroFlow Discovery branding and .zyroflow file naming."
