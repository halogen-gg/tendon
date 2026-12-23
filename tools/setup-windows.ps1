#Requires -Version 7.0
<#
.SYNOPSIS
    Builds the pinned Blood compiler natively on Windows and installs it in .toolchain\windows\blood.
.DESCRIPTION
    Blood 0.0.19 has no Windows download. This links a first compiler from LLVM IR made by
    tools/setup-linux.sh --emit-win-ir, rebuilds the compiler with itself until two builds match
    byte for byte, then builds the standard library store.
.PARAMETER IrDir
    Directory holding the emitted IR (MANIFEST.txt and *.ll).
.PARAMETER EmitLinuxIr
    Also cross-emit the Linux compiler into .toolchain\linux-ir, for machines or WSL setups with too
    little memory to do it themselves.
#>
param(
    [string]$IrDir = "",
    [string]$Toolchain = $env:TENDON_TOOLCHAIN,
    [switch]$EmitLinuxIr
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repo = Split-Path $PSScriptRoot -Parent
if (-not $Toolchain) { $Toolchain = Join-Path $repo '.toolchain' }
if (-not $IrDir) { $IrDir = Join-Path $Toolchain 'win-ir\blood' }
function Get-Lock([string]$Key) { python (Join-Path $PSScriptRoot 'lock.py') $Key }
function Assert-Exit([string]$What) { if ($LASTEXITCODE -ne 0) { throw "$What failed (exit $LASTEXITCODE)" } }

$dl = New-Item -ItemType Directory -Force (Join-Path $Toolchain 'dl')
$work = New-Item -ItemType Directory -Force (Join-Path $Toolchain 'windows\bootstrap')
$out = New-Item -ItemType Directory -Force (Join-Path $Toolchain 'windows\blood')

# LLVM
$llvmVersion = Get-Lock 'llvm.version'
$llvm = Join-Path $Toolchain "llvm-$llvmVersion"
if (-not (Test-Path "$llvm\bin\clang.exe")) {
    $name = Get-Lock 'llvm.windows.archive'
    $file = Join-Path $dl $name
    if (-not (Test-Path $file)) {
        $escaped = [uri]::EscapeDataString($name)
        curl.exe -fsSL --retry 3 -o $file "https://github.com/llvm/llvm-project/releases/download/llvmorg-$llvmVersion/$escaped"
        Assert-Exit 'LLVM download'
    }
    if ((Get-FileHash $file).Hash -ne (Get-Lock 'llvm.windows.sha256')) { throw "SHA-256 mismatch: $file" }
    New-Item -ItemType Directory -Force $llvm | Out-Null
    & "$env:SystemRoot\System32\tar.exe" -xf $file --strip-components=1 -C $llvm
    Assert-Exit 'LLVM extract'
}
$env:PATH = "$llvm\bin;$env:PATH"
$env:BLOOD_CC = "$llvm\bin\clang.exe"
$env:BLOOD_LIBLLVM = $env:BLOOD_LLVM_DLL = "$llvm\bin\LLVM-C.dll"

# MSVC and Windows SDK
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw 'Visual Studio Build Tools with the C++ workload not found' }
Import-Module "$vs\Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
Enter-VsDevShell -VsInstallPath $vs -Arch amd64 -HostArch amd64 -SkipAutomaticLocation | Out-Null

# Source at the pinned commit
$src = Join-Path $Toolchain 'blood-src'
if (-not (Test-Path $src)) {
    git clone -q -c core.autocrlf=false -c core.eol=lf -c core.symlinks=false --depth 1 --branch "v$(Get-Lock 'blood.version')" "$(Get-Lock 'blood.url').git" $src
    Assert-Exit 'git clone'
}
if ((git -C $src rev-parse HEAD) -ne (Get-Lock 'blood.commit')) { throw "blood-src is not at the pinned commit" }

# Same workspace that upstream's tools/stage-bootstrap-ws.sh makes
$ws = Join-Path $work 'ws'
if (Test-Path $ws) { Remove-Item -Recurse -Force $ws }
New-Item -ItemType Directory -Force "$ws\pkg" | Out-Null
Copy-Item "$src\package.blood" $ws
foreach ($line in Get-Content "$src\tools\bootstrap-members.txt") {
    if ($line -and -not $line.StartsWith('#')) { Copy-Item -Recurse "$src\$line" "$ws\$line" }
}
[IO.File]::WriteAllText("$ws\workspace.blood", "Workspace { members: [`"std`", `"compiler`", `"pkg/*`"] }`n")
python (Join-Path $PSScriptRoot 'patch_blood.py') $ws
Assert-Exit 'patching Blood'

function Invoke-Step([string]$Name, [scriptblock]$Body) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    & $Body
    Assert-Exit $Name
    Write-Host ("{0}: {1:N0}s" -f $Name, $sw.Elapsed.TotalSeconds)
}

# Same flags and link line as the emitted bootstrap.ps1, which compiles one shard at a time.
function Build-Seed {
    $manifest = Get-Content "$IrDir\MANIFEST.txt"
    if ($manifest -notcontains 'target: x86_64-pc-windows-msvc') { throw "$IrDir is not Windows IR" }
    if ($manifest -match '^native-src: ') { throw 'IR has native sources; run its bootstrap.ps1 instead' }
    $cflags = (($manifest -match '^cflags: ')[0]).Substring(8).Trim() -split '\s+'
    $listed = @($manifest | Where-Object { $_ -match '^\d{4}-\S+\.ll \d' } | ForEach-Object { ($_ -split ' ')[0] })
    $shards = @(foreach ($line in Get-Content "$IrDir\SHA256SUMS") {
        $hash, $name = $line -split '\s+', 2
        [pscustomobject]@{ Name = $name; Hash = $hash }
    })
    foreach ($s in $shards) {
        if ((Get-FileHash "$IrDir\$($s.Name)").Hash -ne $s.Hash) { throw "SHA-256 mismatch: $($s.Name)" }
    }
    $shards = @($shards | Where-Object Name -Like '*.ll')
    if (-not $listed -or (Compare-Object $listed $shards.Name)) { throw "$IrDir is incomplete" }
    $obj = Join-Path $work 'seed-obj'
    if (Test-Path $obj) { Remove-Item -Recurse -Force $obj }
    New-Item -ItemType Directory $obj | Out-Null
    $jobs = [Math]::Min(16, [Environment]::ProcessorCount)
    $shards | ForEach-Object -ThrottleLimit $jobs -Parallel {
        Push-Location $using:IrDir
        clang.exe -c @using:cflags $_.Name -o (Join-Path $using:obj "$($_.Name).obj")
        if ($LASTEXITCODE -ne 0) { throw "clang failed on $($_.Name)" }
    }
    $objects = $shards | ForEach-Object { '"' + (Join-Path $obj "$($_.Name).obj").Replace('\', '/') + '"' }
    [IO.File]::WriteAllLines("$obj\objects.rsp", [string[]]$objects)
    $link = '-fms-runtime-lib=dll', '-fuse-ld=lld', '-Wl,/Brepro', '-Wl,/NODEFAULTLIB:libcmt', '-Wl,/STACK:8388608',
        '-Wl,/OPT:REF', '-Wl,/OPT:SAFEICF', '-Wl,/DEBUG:NONE', '--target=x86_64-pc-windows-msvc'
    $libs = 'kernel32', 'synchronization', 'bcrypt', 'ws2_32', 'legacy_stdio_definitions', 'msvcrt', 'ucrt', 'vcruntime'
    clang.exe @link -o "$work\blood0.exe" "@$obj\objects.rsp" @($libs | ForEach-Object { "-l$_" })
}

if (-not (Test-Path "$work\blood0.exe")) { Invoke-Step 'link blood0 from IR' { Build-Seed } }

$env:BLOOD_STD_STORE = '0'
$compiler = "$work\blood0.exe"
$previous = ''
Push-Location $ws
try {
    foreach ($n in 1..3) {
        $exe = Join-Path $work "stage$n\blood.exe"
        $store = Join-Path $work "store$n"
        if (Test-Path $store) { Remove-Item -Recurse -Force $store }
        New-Item -ItemType Directory -Force (Split-Path $exe) | Out-Null
        Invoke-Step "stage $n" { & $compiler --db $store build blood.drive.main --target x86_64-pc-windows-msvc -o $exe }
        $hash = (Get-FileHash $exe).Hash.ToLower()
        Write-Host "stage $n sha256 $hash"
        $compiler = $exe
        if ($hash -eq $previous) { break }
        if ($n -eq 3) { throw 'the compiler did not reproduce itself: stage 2 and stage 3 differ' }
        $previous = $hash
    }
    Copy-Item $compiler "$out\blood.exe" -Force
    if (Test-Path "$out\std-store") { Remove-Item -Recurse -Force "$out\std-store" }
    Invoke-Step 'std-store' { & "$out\blood.exe" build --std-store "$out\std-store" }
    if ($EmitLinuxIr) {
        $ir = Join-Path $Toolchain 'linux-ir'
        if (Test-Path $ir) { Remove-Item -Recurse -Force $ir }
        New-Item -ItemType Directory $ir | Out-Null
        Invoke-Step 'Linux IR' { & "$out\blood.exe" --db "$work\store-linux" build --emit ir --target x86_64-unknown-linux-gnu blood.drive.main -o "$ir\blood" }
        $sums = Get-ChildItem "$ir\blood" -File | Sort-Object Name | ForEach-Object { "$((Get-FileHash $_).Hash.ToLower())  $($_.Name)" }
        [IO.File]::WriteAllText("$ir\blood\SHA256SUMS", ($sums -join "`n") + "`n")
    }
} finally { Pop-Location }
Remove-Item Env:BLOOD_STD_STORE
& "$out\blood.exe" --version
Assert-Exit 'blood --version'
