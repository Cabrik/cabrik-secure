# Räumt weg, was beim Bauen und Testen liegen bleibt — und nur das.
#
# # Warum es das gibt
#
# Cargo räumt `target/` nie selbst auf. Jede neue Fassung einer
# Abhängigkeit, jede Änderung an Merkmalen oder Profil legt einen neuen Satz
# Artefakte NEBEN die alten; die inkrementellen Stände wachsen mit. Am
# 22.12.2026 belegte `target/` 20,5 GiB, davon 32 Fassungen von
# `cabrik_core` und 454 inkrementelle Stände. Ein frischer Bau braucht
# rund 3 GiB.
#
# # Was es wegräumt
#
# - `target/` und `fuzz/target/`. Alles darin entsteht beim nächsten Bauen
#   neu; der erste Lauf danach dauert ein paar Minuten länger.
# - Die Ordner der Tests unter `%TEMP%`, alle `cabrik-*`. Das Programm
#   selbst legt dort nichts ab, nur die Tests.
#
# # Was es NICHT anfasst
#
# `node_modules/`, `.venv/`, `crates/cabrik-fenster/gen/`, alles unter
# `%APPDATA%\CabrikSecure` — dort liegen echte Schlüssel — und nichts
# außerhalb dieses Ordners und der Testordner.
#
# # Aufruf
#
#     .\aufraeumen.ps1            # zeigt, was belegt ist, und räumt auf
#     .\aufraeumen.ps1 -Zeigen    # zeigt nur
#     .\aufraeumen.ps1 -Hinweis   # eine Zeile, wenn `target/` über der
#                                 # Grenze liegt; sonst nichts.
#                                 # `pruefung.ps1` ruft es so am Ende auf.

param(
    [switch]$Zeigen,
    [switch]$Hinweis
)

$ErrorActionPreference = "Continue"
$wurzel = $PSScriptRoot

# Ab hier lohnt sich das Aufräumen: gut das Dreifache eines frischen Baus.
# Darunter wäre es nur ein langsamerer nächster Lauf.
$grenze = 10GB

# Zählt über die Einträge des Verzeichnisses selbst; die Länge kommt mit,
# ohne jede Datei einzeln zu öffnen. `Get-ChildItem -Recurse` bräuchte für
# die Zehntausenden Dateien in `target/` ein Vielfaches.
function Belegt([string]$Pfad) {
    $summe = [int64]0
    if (-not (Test-Path -LiteralPath $Pfad)) { return $summe }
    try {
        $alle = ([IO.DirectoryInfo]$Pfad).EnumerateFiles("*", [IO.SearchOption]::AllDirectories)
        foreach ($datei in $alle) { $summe += $datei.Length }
    } catch {
        # Ein Ordner verschwand oder war gesperrt, während gezählt wurde.
        # Für einen Hinweis reicht die Summe bis dahin.
    }
    return $summe
}

function Lesbar([int64]$Bytes) {
    if ($Bytes -ge 1GB) { return "{0:N1} GiB" -f ($Bytes / 1GB) }
    return "{0:N0} MiB" -f ($Bytes / 1MB)
}

$target = Join-Path $wurzel "target"

if ($Hinweis) {
    $belegt = Belegt $target
    if ($belegt -gt $grenze) {
        Write-Host ""
        Write-Host ("Hinweis: target/ belegt {0}. .\aufraeumen.ps1 räumt es weg." -f (Lesbar $belegt)) -ForegroundColor Yellow
    }
    exit 0
}

$bauten = @(
    @{ Name = "target/"; Pfad = $target; Manifest = (Join-Path $wurzel "Cargo.toml") },
    @{ Name = "fuzz/target/"; Pfad = (Join-Path $wurzel "fuzz\target"); Manifest = (Join-Path $wurzel "fuzz\Cargo.toml") }
)
$temp = [IO.Path]::GetTempPath()
$testordner = @(Get-ChildItem -LiteralPath $temp -Directory -Filter "cabrik-*" -ErrorAction SilentlyContinue)

Write-Host ""
$vorher = [int64]0
foreach ($bau in $bauten) {
    $bau.Belegt = Belegt $bau.Pfad
    $vorher += $bau.Belegt
    Write-Host ("  {0,-14} {1,10}" -f $bau.Name, (Lesbar $bau.Belegt))
}
$tests = [int64]0
foreach ($ordner in $testordner) { $tests += Belegt $ordner.FullName }
$vorher += $tests
Write-Host ("  {0,-14} {1,10}   {2} Ordner in {3}" -f "Testordner", (Lesbar $tests), $testordner.Count, $temp)

if ($Zeigen) { exit 0 }

Write-Host ""
$fehler = 0
foreach ($bau in $bauten) {
    if (-not (Test-Path -LiteralPath $bau.Pfad)) { continue }
    Write-Host "=== $($bau.Name)" -ForegroundColor Cyan
    cargo clean --manifest-path $bau.Manifest
    if ($LASTEXITCODE -ne 0) {
        $fehler++
        Write-Host "    nicht alles gelöscht — läuft noch ein Programm aus diesem Ordner?" -ForegroundColor Red
    }
}
foreach ($ordner in $testordner) {
    Remove-Item -LiteralPath $ordner.FullName -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $ordner.FullName) {
        $fehler++
        Write-Host "    nicht gelöscht: $($ordner.FullName)" -ForegroundColor Red
    }
}

$nachher = [int64]0
foreach ($bau in $bauten) { $nachher += Belegt $bau.Pfad }
foreach ($ordner in $testordner) { $nachher += Belegt $ordner.FullName }

Write-Host ""
Write-Host ("Frei geworden: {0}." -f (Lesbar ($vorher - $nachher))) -ForegroundColor Green
if ($fehler -gt 0) { exit 1 }
exit 0
