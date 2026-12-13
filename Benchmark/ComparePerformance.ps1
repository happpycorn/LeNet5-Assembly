[CmdletBinding()]
param(
    [ValidateRange(1, 1000)][int]$Repetitions = 25,
    [string]$CsvPath
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$engine = Join-Path $project 'Demo\2-Recognize.exe'
$weights = Join-Path $project 'data\weights.bin'
$imagesFile = Join-Path $PSScriptRoot 'fixtures\test_images.bin'
$images = [IO.File]::ReadAllBytes($imagesFile)
$frameBytes = 4096
if ($images.Length -eq 0 -or $images.Length % $frameBytes -ne 0) {
    throw 'Benchmark input must contain complete 32x32 float32 frames.'
}
$imageCount = $images.Length / $frameBytes
$layers = 'C1', 'S2', 'C3', 'S4', 'FC5', 'FC6'

function Build-Control([string]$Output, [string[]]$Flags) {
    $source = Join-Path $PSScriptRoot 'lenet_bench.c'
    $compiler = Get-Command i686-w64-mingw32-gcc -ErrorAction SilentlyContinue
    if ($compiler) {
        & $compiler.Source @Flags -o $Output $source
    } else {
        $wslSource = & wsl.exe --exec wslpath -a $source
        if ($LASTEXITCODE -ne 0) { throw 'Cannot resolve the C source path in WSL.' }
        $wslOutput = & wsl.exe --exec wslpath -a $Output
        if ($LASTEXITCODE -ne 0) { throw 'Cannot resolve the output path in WSL.' }
        & wsl.exe --exec i686-w64-mingw32-gcc @Flags -o $wslOutput $wslSource
    }
    if ($LASTEXITCODE -ne 0) { throw 'Could not build the 32-bit C benchmark with MinGW-w64 GCC.' }
}

function Start-Worker([string]$Name, [string]$Executable, [string]$Arguments) {
    $start = [Diagnostics.ProcessStartInfo]::new($Executable, $Arguments)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.EnvironmentVariables['LENET_GUI_WORKER'] = '1'
    $start.EnvironmentVariables['LENET_BENCHMARK'] = '1'
    $samples = @{}
    foreach ($layer in $layers) { $samples[$layer] = [Collections.Generic.List[uint32]]::new() }
    return [PSCustomObject]@{
        Name = $Name
        Process = [Diagnostics.Process]::Start($start)
        Samples = $samples
    }
}

function Read-Frame($Worker, [int]$ImageIndex) {
    $inputStream = $Worker.Process.StandardInput.BaseStream
    $outputStream = $Worker.Process.StandardOutput.BaseStream
    $inputStream.Write($images, $ImageIndex * $frameBytes, $frameBytes)
    $inputStream.Flush()

    # Ten float32 scores followed by six uint32 QPC durations.
    $reply = [byte[]]::new(64)
    for ($read = 0; $read -lt $reply.Length; ) {
        $task = $outputStream.ReadAsync($reply, $read, $reply.Length - $read)
        if (-not $task.Wait(10000) -or $task.Result -eq 0) {
            throw "Incomplete benchmark response from $($Worker.Name)."
        }
        $read += $task.Result
    }
    return ,$reply
}

function Get-Median([uint32[]]$Values) {
    $sorted = @($Values | Sort-Object)
    $middle = [int][Math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2) { return $sorted[$middle] }
    return ([double]$sorted[$middle - 1] + $sorted[$middle]) / 2.0
}

$temporary = Join-Path ([IO.Path]::GetTempPath()) ('lenet-benchmark-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temporary | Out-Null
$cO0 = Join-Path $temporary 'c-o0.exe'
$cO3 = Join-Path $temporary 'c-o3.exe'
$workers = [Collections.Generic.List[object]]::new()
try {
    & (Join-Path $project 'src\BuildEngine.cmd') | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Could not build the MASM engine.' }
    Build-Control -Output $cO0 -Flags @('-O0')
    Build-Control -Output $cO3 -Flags @('-O3', '-mavx2', '-mfma')
    $workers.Add((Start-Worker 'MASM x87' $engine ''))
    $workers.Add((Start-Worker 'C -O0' $cO0 ('"' + $weights + '"')))
    $workers.Add((Start-Worker 'C -O3 AVX2/FMA' $cO3 ('"' + $weights + '"')))

    $maxError = 0.0
    for ($pass = -3; $pass -lt $Repetitions; $pass++) {
        for ($imageIndex = 0; $imageIndex -lt $imageCount; $imageIndex++) {
            $reference = $null
            foreach ($worker in $workers) {
                $reply = Read-Frame $worker $imageIndex
                if ($pass -lt 0) { continue }
                if ($null -eq $reference) {
                    $reference = $reply
                } else {
                    for ($digit = 0; $digit -lt 10; $digit++) {
                        $error = [Math]::Abs([double][BitConverter]::ToSingle($reply, $digit * 4) -
                            [BitConverter]::ToSingle($reference, $digit * 4))
                        $maxError = [Math]::Max($maxError, $error)
                    }
                }
                for ($layer = 0; $layer -lt $layers.Count; $layer++) {
                    $worker.Samples[$layers[$layer]].Add([BitConverter]::ToUInt32($reply, 40 + 4 * $layer))
                }
            }
        }
    }
    if ([double]::IsNaN($maxError) -or $maxError -gt 0.0001) {
        throw "The FP32 scores differed by $maxError; the timings cannot be compared."
    }
    foreach ($worker in $workers) {
        $worker.Process.StandardInput.Close()
        if (-not $worker.Process.WaitForExit(5000) -or $worker.Process.ExitCode -ne 0) {
            throw "Benchmark worker $($worker.Name) did not exit cleanly."
        }
    }

    $results = foreach ($worker in $workers) {
        foreach ($layer in $layers) {
            $median = Get-Median ($worker.Samples[$layer].ToArray())
            [PSCustomObject]@{
                Implementation = $worker.Name
                Layer = $layer
                Samples = $worker.Samples[$layer].Count
                MedianMicroseconds = [Math]::Round($median * 1000000.0 / [Diagnostics.Stopwatch]::Frequency, 2)
            }
        }
    }
    if ($CsvPath) {
        $csvOptions = @{ LiteralPath = $CsvPath }
        if ($PSVersionTable.PSVersion.Major -lt 6) { $csvOptions.NoTypeInformation = $true }
        $results | Export-Csv @csvOptions
    }
    Write-Host "$imageCount images, $Repetitions measured passes, 3 warmup passes."
    Write-Host "Maximum absolute score difference versus MASM: $maxError"
    $results
} finally {
    foreach ($worker in $workers) {
        if (-not $worker.Process.HasExited) {
            $worker.Process.Kill()
            $worker.Process.WaitForExit()
        }
        $worker.Process.Dispose()
    }
    foreach ($file in $cO0, $cO3) {
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    }
    Remove-Item -LiteralPath $temporary
}
