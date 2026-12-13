# compare_golden.ps1 - checks the archived MASM layer dump against the
# original PyTorch outputs, layer by layer.
#
#   archive\asm_layers.bin   written by the old MASM batch run (10 images)
#   fixtures\golden_i.bin     written by export_bin.py (8010 floats each)
#
# Layer order in both: c1(4704) s2(1176) c3(1600) s4(400) fc5(120) fc6(10).
# Passes when every element satisfies |asm - golden| <= Tol.
#
# Usage: powershell -File FinalProject\Benchmark\compare_golden.ps1

param([double]$Tol = 1e-4, [int]$NumImages = 10)

$ErrorActionPreference = 'Stop'
$fixtures = Join-Path $PSScriptRoot 'fixtures'
$archive = Join-Path $PSScriptRoot 'archive'
$layers = @(
    @{ Name = 'c1';  Size = 4704 },
    @{ Name = 's2';  Size = 1176 },
    @{ Name = 'c3';  Size = 1600 },
    @{ Name = 's4';  Size = 400 },
    @{ Name = 'fc5'; Size = 120 },
    @{ Name = 'fc6'; Size = 10 }
)
$perImage = 8010

function Read-Floats([string]$path) {
    $bytes = [System.IO.File]::ReadAllBytes($path)
    $n = $bytes.Length / 4
    $out = New-Object 'single[]' $n
    [System.Buffer]::BlockCopy($bytes, 0, $out, 0, $bytes.Length)
    return , $out
}

$asm = Read-Floats (Join-Path $archive 'asm_layers.bin')
if ($asm.Length -ne $perImage * $NumImages) {
    throw "asm_layers.bin has $($asm.Length) floats, expected $($perImage * $NumImages)"
}

$maxErr = @{}
foreach ($l in $layers) { $maxErr[$l.Name] = 0.0 }
$failed = 0

for ($i = 0; $i -lt $NumImages; $i++) {
    $gold = Read-Floats (Join-Path $fixtures "golden_$i.bin")
    if ($gold.Length -ne $perImage) { throw "golden_$i.bin has $($gold.Length) floats" }
    $ofs = 0
    foreach ($l in $layers) {
        $worst = 0.0; $worstAt = -1
        for ($k = 0; $k -lt $l.Size; $k++) {
            $d = [math]::Abs([double]$asm[$i * $perImage + $ofs + $k] - [double]$gold[$ofs + $k])
            if ($d -gt $worst) { $worst = $d; $worstAt = $k }
        }
        if ($worst -gt $maxErr[$l.Name]) { $maxErr[$l.Name] = $worst }
        if ($worst -gt $Tol) {
            $failed++
            Write-Host ("FAIL image {0} layer {1}: max err {2:E3} at element {3}" -f $i, $l.Name, $worst, $worstAt)
        }
        $ofs += $l.Size
    }
}

Write-Host ""
Write-Host "Max |asm - golden| per layer over $NumImages images (tol $Tol):"
foreach ($l in $layers) {
    $flag = if ($maxErr[$l.Name] -le $Tol) { 'OK' } else { 'FAIL' }
    Write-Host ("  {0,-4} {1:E3}  {2}" -f $l.Name, $maxErr[$l.Name], $flag)
}
if ($failed -eq 0) { Write-Host "`nAll layers match."; exit 0 }
else { Write-Host "`n$failed image/layer pairs out of tolerance."; exit 1 }
