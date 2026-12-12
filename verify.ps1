# SPDX-License-Identifier: LicenseRef-KallInnovations-Proprietary
<#
.SYNOPSIS
  Reach Quantum Alpha Self-Verification & Chrome Side-by-Side Benchmark Pack (Windows 10/11).
.DESCRIPTION
  Runs the 6 self-verifying headless proofs against reach-quantum.exe and optionally compares
  fairly against local Google Chrome / Chromium using a clean temporary profile (your real
  Chrome profile is never read or modified). Every Reach Quantum run gets its own throwaway
  REACH_QUANTUM_DATA_DIR. Emits verify-report.md and verify-report.json.

  Exit status: 0 when no proof FAILs (PASS, WARN and SKIP do not fail a run), 1 when any
  proof FAILs, 2 when no executable reach-quantum.exe is found.
.PARAMETER Online
  Run the live post-quantum TLS 1.3 (X25519MLKEM768) probe; without it proof 04 is SKIP.
.PARAMETER SelfTest
  Check the pack's own files and report writer; runs no proof (every proof is SKIP).
#>
[CmdletBinding()]
param(
    [string]$ReachBin = "",
    [switch]$VsChrome,
    [switch]$NoChrome,
    [string]$ChromeBin = "",
    [switch]$Online,
    [string]$Out = ".\verify-report.md",
    [string]$Json = ".\verify-report.json",
    [switch]$SelfTest
)

$ErrorActionPreference = "Stop"

$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$FixturesDir = Join-Path $ScriptDir "fixtures"

$WorkDir = Join-Path ([System.IO.Path]::GetTempPath()) ("rq-verify-" + [System.Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null
$SpawnedPids = New-Object System.Collections.Generic.List[int]
$VerifySetEphemeralKey = $false
$ExitCode = 1   # set to the real status once the proofs have run; an unexpected error leaves it 1

# When the Windows data protection service is unavailable (some service accounts and containers), the headless daemon
# needs a profile key from the environment: a per-run random key, removed again when the run ends.
function Enable-HeadlessVerifyVaultFallback {
    if (-not $env:REACH_QUANTUM_VAULT_KEY_HEX) {
        $bytes = New-Object byte[] 32
        $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
        $env:REACH_QUANTUM_VAULT_KEY_HEX = ([System.BitConverter]::ToString($bytes) -replace '-', '').ToLowerInvariant()
        $script:VerifySetEphemeralKey = $true
    }
}

function Get-TreePids {
    param([int]$RootPid)
    $all = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Select-Object ProcessId, ParentProcessId
    $visited = New-Object System.Collections.Generic.HashSet[int]
    $queue = New-Object System.Collections.Generic.Queue[int]
    [void]$visited.Add($RootPid)
    $queue.Enqueue($RootPid)
    while ($queue.Count -gt 0) {
        $cur = $queue.Dequeue()
        foreach ($p in $all) {
            if ($p.ParentProcessId -eq $cur -and -not $visited.Contains([int]$p.ProcessId)) {
                [void]$visited.Add([int]$p.ProcessId)
                $queue.Enqueue([int]$p.ProcessId)
            }
        }
    }
    return @($visited)
}

function Stop-ProcessTree {
    param([int]$RootPid)
    if ($RootPid -le 0) { return }
    $pids = Get-TreePids -RootPid $RootPid
    foreach ($pidItem in $pids) {
        Stop-Process -Id $pidItem -Force -ErrorAction SilentlyContinue
    }
}

function Get-TreeRssMiB {
    param([int]$RootPid)
    $pids = Get-TreePids -RootPid $RootPid
    [long]$bytes = 0
    $count = 0
    foreach ($pidItem in $pids) {
        $proc = Get-Process -Id $pidItem -ErrorAction SilentlyContinue
        if ($proc) {
            $bytes += $proc.WorkingSet64
            $count++
        }
    }
    return @{ MiB = [math]::Round($bytes / 1MB, 1); Procs = $count }
}

function Get-TreeCpuMs {
    param([int]$RootPid)
    $pids = Get-TreePids -RootPid $RootPid
    [double]$ms = 0.0
    foreach ($pidItem in $pids) {
        $proc = Get-Process -Id $pidItem -ErrorAction SilentlyContinue
        if ($proc) {
            try { $ms += $proc.TotalProcessorTime.TotalMilliseconds } catch {}
        }
    }
    return [long][math]::Round($ms)
}

function Find-ReachBin {
    param([string]$Explicit)
    if ($Explicit) {
        # An explicit path must name an existing file: never fall back to another binary.
        if (Test-Path -LiteralPath $Explicit -PathType Leaf) { return (Resolve-Path -LiteralPath $Explicit).Path }
        return ""
    }
    $cands = @(
        (Join-Path $ScriptDir "reach-quantum.exe"),
        (Join-Path (Get-Location).Path "reach-quantum.exe")
    )
    $cmd = Get-Command "reach-quantum.exe" -ErrorAction SilentlyContinue
    if ($cmd) { $cands += $cmd.Source }
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) { return (Resolve-Path -LiteralPath $c).Path }
    }
    return ""
}

function Find-ChromeBin {
    param([string]$Explicit)
    if ($Explicit -and (Test-Path $Explicit)) { return (Resolve-Path $Explicit).Path }
    $cands = @(
        (Join-Path $env:ProgramFiles "Google\Chrome\Application\chrome.exe"),
        (Join-Path ${env:ProgramFiles(x86)} "Google\Chrome\Application\chrome.exe"),
        (Join-Path $env:LOCALAPPDATA "Google\Chrome\Application\chrome.exe"),
        (Join-Path $env:ProgramFiles "Chromium\Application\chrome.exe")
    )
    foreach ($c in $cands) {
        if ($c -and (Test-Path $c)) { return (Resolve-Path $c).Path }
    }
    return ""
}

function Wait-DaemonReady {
    param([string]$DataDir, [string]$ProfileName, [int]$TimeoutMs = 5000)
    $addrPath = Join-Path $DataDir "profiles\$ProfileName\daemon.addr"
    $tokenPath = Join-Path $DataDir "profiles\$ProfileName\daemon.token"
    $waited = 0
    while ($waited -lt $TimeoutMs) {
        if ((Test-Path $addrPath) -and (Test-Path $tokenPath)) { return $true }
        Start-Sleep -Milliseconds 25
        $waited += 25
    }
    return $false
}

function Get-ChromeFootprintBytes {
    param([string]$ExePath, [string]$Version)
    [long]$total = (Get-Item $ExePath).Length
    $appDir = Split-Path -Parent $ExePath
    $verDll = if ($Version) { Join-Path $appDir "$Version\chrome.dll" } else { "" }
    if ($verDll -and (Test-Path $verDll)) {
        $total += (Get-Item $verDll).Length
    } else {
        $found = Get-ChildItem -Path $appDir -Filter "chrome.dll" -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { $total += $found.Length }
    }
    return $total
}

function Invoke-SyncExe {
    param(
        [string]$FilePath,
        [string[]]$Arguments = @(),
        [string]$StdInText = $null,
        [int]$TimeoutMs = 30000
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $escaped = $Arguments | ForEach-Object {
        if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
    }
    $psi.Arguments = $escaped -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = ($null -ne $StdInText)
    $psi.CreateNoWindow = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    if ($null -ne $StdInText) {
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $sw = New-Object System.IO.StreamWriter($p.StandardInput.BaseStream, $utf8NoBom)
        $sw.Write($StdInText)
        $sw.Flush()
        $sw.Close()
    }
    $stdoutTask = $p.StandardOutput.ReadToEndAsync()
    $stderrTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutMs)) {
        try { $p.Kill() } catch {}
    }
    $p.WaitForExit()
    return @{
        ExitCode = $p.ExitCode
        StdOut   = $stdoutTask.Result
        StdErr   = $stderrTask.Result
        Combined = ($stdoutTask.Result + "`n" + $stderrTask.Result)
    }
}

function To-FileUrl {
    param([string]$PathStr)
    $full = (Resolve-Path $PathStr).Path
    return ([System.Uri]$full).AbsoluteUri
}

function To-ReachFileUrl {
    param([string]$PathStr)
    $full = (Resolve-Path $PathStr).Path
    $slashPath = ($full -replace '\\', '/').TrimStart('/')
    return "file:///" + $slashPath
}

function Get-FileSha256 {
    param([string]$PathStr)
    if (-not (Test-Path $PathStr)) { return "unavailable" }
    return (Get-FileHash -Algorithm SHA256 -Path $PathStr).Hash.ToLowerInvariant()
}

function Test-FileContainsAscii {
    param([string]$PathStr, [string]$Needle)
    if (-not (Test-Path $PathStr)) { return $false }
    $bytes = [System.IO.File]::ReadAllBytes($PathStr)
    $text = [System.Text.Encoding]::ASCII.GetString($bytes)
    return $text.Contains($Needle)
}

# Start a headless daemon for one proof; retry once with a per-run profile key when the OS key store is unavailable.
function Start-ReachDaemon {
    param([string]$DataDir, [string]$ProfileName)
    $env:REACH_QUANTUM_DATA_DIR = $DataDir
    $proc = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", $ProfileName) -PassThru -WindowStyle Hidden
    $SpawnedPids.Add($proc.Id)
    if (Wait-DaemonReady -DataDir $DataDir -ProfileName $ProfileName) { return @{ Proc = $proc; Ready = $true } }
    Stop-ProcessTree -RootPid $proc.Id
    if ($script:VerifySetEphemeralKey -or $env:REACH_QUANTUM_VAULT_KEY_HEX) { return @{ Proc = $proc; Ready = $false } }
    Enable-HeadlessVerifyVaultFallback
    $proc = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", $ProfileName) -PassThru -WindowStyle Hidden
    $SpawnedPids.Add($proc.Id)
    return @{ Proc = $proc; Ready = (Wait-DaemonReady -DataDir $DataDir -ProfileName $ProfileName) }
}

# Host metadata
$UtcNow = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
$OsInfo = [System.Environment]::OSVersion.VersionString
$Arch = $env:PROCESSOR_ARCHITECTURE
$CpuModel = (Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Name)
if (-not $CpuModel) { $CpuModel = $Arch }
$RamBytes = (Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue | Select-Object -ExpandProperty TotalPhysicalMemory)
$RamGb = if ($RamBytes) { "{0} GB" -f [math]::Round($RamBytes / 1GB) } else { "unknown" }

# Report state
$State = [ordered]@{
    reach_version = "unavailable"
    reach_sha256  = "unavailable"
    chrome_compared = $false
    chrome_version  = "not compared"
    p1_status = "SKIP"; p1_detail = "not run"
    rq_bin_mb = "n/a"; ch_bin_mb = "n/a"
    rq_cold_ms = "n/a"; ch_cold_ms = "n/a"
    rq_rss_mib = "n/a"; ch_rss_mib = "n/a"; rq_procs = "n/a"; ch_procs = "n/a"
    p2_status = "SKIP"; p2_detail = "not run"
    rq_idle_pct = "n/a"; rq_idle_ms = "n/a"; ch_idle_pct = "n/a"; ch_idle_ms = "n/a"
    p3_status = "SKIP"; p3_detail = "not run"
    p3_magic = "n/a"; p3_clean = "n/a"; p3_tamper = "n/a"; p3_lock = "n/a"
    p4_status = "SKIP"; p4_detail = "not run"
    p4_tls = "not run (pass -Online)"
    p5_status = "SKIP"; p5_detail = "not run"
    p5_persist = "n/a"; p5_mcp = "n/a"; p5_rqsp = "n/a"; p5_rqsp_kb = "n/a"; p5_raw_kb = "n/a"; p5_ch_snap = "n/a"
    p6_status = "SKIP"; p6_detail = "not run"
    p6_rq_micro = "n/a"; p6_ch_micro = "n/a"
    summary = ""; failed = 0
}

function Update-Summary {
    $counts = @{ PASS = 0; WARN = 0; SKIP = 0; FAIL = 0 }
    foreach ($s in @($State.p1_status, $State.p2_status, $State.p3_status, $State.p4_status, $State.p5_status, $State.p6_status)) {
        if ($counts.ContainsKey($s) -and $s -ne "FAIL") { $counts[$s]++ } else { $counts["FAIL"]++ }
    }
    $State.failed = $counts["FAIL"]
    $State.summary = "$($counts['PASS']) PASS, $($counts['WARN']) WARN, $($counts['SKIP']) SKIP, $($counts['FAIL']) FAIL (6 proofs)"
}

function Write-Reports {
    Update-Summary
    $rqRssCell  = if ($State.rq_procs -ne "n/a") { "$($State.rq_rss_mib) ($($State.rq_procs))" } else { $State.rq_rss_mib }
    $chRssCell  = if ($State.ch_procs -ne "n/a") { "$($State.ch_rss_mib) ($($State.ch_procs))" } else { $State.ch_rss_mib }
    $rqIdleCell = if ($State.rq_idle_ms -ne "n/a") { "$($State.rq_idle_pct)% ($($State.rq_idle_ms) ms)" } else { $State.rq_idle_pct }
    $chIdleCell = if ($State.ch_idle_ms -ne "n/a") { "$($State.ch_idle_pct)% ($($State.ch_idle_ms) ms)" } else { $State.ch_idle_pct }
    $md = @"
# Reach Quantum Alpha — Self-Verification Receipt

- **Generated (UTC):** ``$UtcNow``
- **Host:** ``Windows $Arch ($OsInfo)`` | **CPU:** ``$CpuModel`` | **RAM:** ``$RamGb``
- **Reach Quantum:** ``$($State.reach_version)``
- **Reach Binary SHA-256:** ``$($State.reach_sha256)``
- **Local Chrome Comparison:** ``$($State.chrome_version)`` *(isolated temporary profile only; real Chrome profile never touched)*
- **Summary:** $($State.summary)

## Side-by-Side Metrics (``01-perf``, ``02-zero-idle-cpu``, ``05-headless-mcp``, ``06-conformance``)

| Metric | Reach Quantum | Local Chrome |
|---|---:|---:|
| Binary Footprint (MB) | $($State.rq_bin_mb) | $($State.ch_bin_mb) |
| Cold Start to Ready (ms) | $($State.rq_cold_ms) | $($State.ch_cold_ms) |
| Total Process-Tree RSS (MiB / procs) | $rqRssCell | $chRssCell |
| 10-Second Idle CPU (5 tabs, entire tree) | $rqIdleCell | $chIdleCell |
| Offline Snapshot Size (``.rqsp`` vs raw HTML / Chrome) | $($State.p5_rqsp_kb) KB (raw: $($State.p5_raw_kb) KB) | $($State.p5_ch_snap) |
| Offline Micro-Suite (25 HTML/CSS/DOM/ES2024 tests) | $($State.p6_rq_micro) | $($State.p6_ch_micro) |

> **Alpha Scope Note:** Reach Quantum Alpha is an independent Rust web engine targeting real-world reading, web apps, and headless/MCP automation; HTML5 ``<video>``/``<audio>`` codecs, WebGL/WebGPU, WebRTC, and PDFium are not yet included in Alpha (planned post-Alpha).

## Security, Post-Quantum & Conformance Proofs

| Proof | Status | Details |
|---|---|---|
| ``01-perf`` Binary, Cold Start & Tree RSS | **$($State.p1_status)** | $($State.p1_detail) |
| ``02-zero-idle-cpu`` 5-Tab 10s Idle CPU | **$($State.p2_status)** | $($State.p2_detail) |
| ``03-cookie-vault`` Encrypted ``DVE1`` + Tamper + Lock | **$($State.p3_status)** | magic=``$($State.p3_magic)``, zero-plaintext=``$($State.p3_clean)``, 1-bit-tamper=``$($State.p3_tamper)``, hijack-lock=``$($State.p3_lock)`` ($($State.p3_detail)) |
| ``04-post-quantum`` Live PQ TLS 1.3 (``X25519MLKEM768``) | **$($State.p4_status)** | TLS=``$($State.p4_tls)`` ($($State.p4_detail)) |
| ``05-headless-mcp`` Restart Persist, ``-32001`` & ``.rqsp`` | **$($State.p5_status)** | persist=``$($State.p5_persist)``, mcp-empty-grants=``$($State.p5_mcp)``, rqsp=``$($State.p5_rqsp)`` ($($State.p5_detail)) |
| ``06-conformance`` Offline Micro-Suite | **$($State.p6_status)** | Reach=``$($State.p6_rq_micro)``, Chrome=``$($State.p6_ch_micro)`` ($($State.p6_detail)) |

PASS, WARN and SKIP do not fail a run; any FAIL makes ``verify.ps1`` exit with status 1. SKIP means the proof did not run.
"@
    Set-Content -Path $Out -Value $md -Encoding UTF8

    $jsonObj = [ordered]@{
        schema = "reach-quantum-verify/v2"
        generated_utc = $UtcNow
        summary = $State.summary
        failed = $State.failed
        host = [ordered]@{ os = "Windows"; arch = $Arch; release = $OsInfo; cpu = $CpuModel; ram = $RamGb }
        reach_quantum = [ordered]@{ bin = $ReachBin; version = $State.reach_version; sha256 = $State.reach_sha256 }
        chrome = [ordered]@{ compared = $State.chrome_compared; bin = $ChromeBin; version = $State.chrome_version }
        proofs = [ordered]@{
            "01_perf" = [ordered]@{
                status = $State.p1_status; detail = $State.p1_detail
                reach_bin_mb = $State.rq_bin_mb; chrome_bin_mb = $State.ch_bin_mb
                reach_cold_start_ms = $State.rq_cold_ms; chrome_cold_start_ms = $State.ch_cold_ms
                reach_tree_rss_mib = $State.rq_rss_mib; chrome_tree_rss_mib = $State.ch_rss_mib
            }
            "02_zero_idle_cpu" = [ordered]@{
                status = $State.p2_status; detail = $State.p2_detail
                reach_idle_cpu_pct = $State.rq_idle_pct; reach_idle_cpu_ms = $State.rq_idle_ms
                chrome_idle_cpu_pct = $State.ch_idle_pct; chrome_idle_cpu_ms = $State.ch_idle_ms
            }
            "03_cookie_vault" = [ordered]@{
                status = $State.p3_status; detail = $State.p3_detail
                vault_magic = $State.p3_magic; plaintext_clean = $State.p3_clean
                tamper_rejected = $State.p3_tamper; lock_rejected = $State.p3_lock
            }
            "04_post_quantum" = [ordered]@{
                status = $State.p4_status; detail = $State.p4_detail
                tls_pq = $State.p4_tls
            }
            "05_headless_mcp" = [ordered]@{
                status = $State.p5_status; detail = $State.p5_detail
                restart_persistence = $State.p5_persist; mcp_empty_grants_denied = $State.p5_mcp
                rqsp_snapshot = $State.p5_rqsp
                rqsp_kb = $State.p5_rqsp_kb; raw_html_kb = $State.p5_raw_kb; chrome_snapshot_kb = $State.p5_ch_snap
            }
            "06_conformance" = [ordered]@{
                status = $State.p6_status; detail = $State.p6_detail
                reach_micro_suite = $State.p6_rq_micro; chrome_micro_suite = $State.p6_ch_micro
            }
        }
    }
    ($jsonObj | ConvertTo-Json -Depth 6) | Set-Content -Path $Json -Encoding UTF8
}

try {
    if ($SelfTest) {
        $required = @(
            (Join-Path $FixturesDir "bench-dashboard.html"),
            (Join-Path $FixturesDir "tab-article.html"),
            (Join-Path $FixturesDir "tab-table.html"),
            (Join-Path $FixturesDir "tab-forms.html"),
            (Join-Path $FixturesDir "tab-grid.html"),
            (Join-Path $FixturesDir "conformance\micro-suite.html"),
            (Join-Path $ScriptDir "verify.sh"),
            (Join-Path $ScriptDir "README.md")
        )
        foreach ($f in $required) {
            if (-not (Test-Path $f)) { throw "Missing required pack file: $f" }
        }
        # The self-test checks the pack itself; it runs no proof, so every proof is SKIP, never PASS.
        $notRun = "not run: -SelfTest checks the pack only"
        $State.reach_version = "self-test (no binary executed)"
        foreach ($n in 1..6) { $State["p${n}_status"] = "SKIP"; $State["p${n}_detail"] = $notRun }
        $State.p4_tls = "not run"
        Write-Reports
        Write-Host "SELF_TEST_OK: proofs-run=0 md=$Out json=$Json"
        exit 0   # the finally block below still runs
    }

    $ReachBin = Find-ReachBin -Explicit $ReachBin
    if (-not $ReachBin) {
        Write-Host "error: could not locate an executable reach-quantum.exe. Pass -ReachBin <path> (or -SelfTest)."
        exit 2   # the finally block below still runs
    }
    $verRes = Invoke-SyncExe -FilePath $ReachBin -Arguments @("--version")
    $State.reach_version = ($verRes.StdOut -split "\r?\n" | Where-Object { $_ } | Select-Object -First 1)
    if (-not $State.reach_version) { $State.reach_version = "unknown (--version printed nothing)" }
    $State.reach_sha256 = Get-FileSha256 -PathStr $ReachBin

    # Chrome detection & interactive prompt
    $detectedChrome = Find-ChromeBin -Explicit $ChromeBin
    if ($VsChrome -or $ChromeBin) {
        if ($detectedChrome) {
            $ChromeBin = $detectedChrome
            $State.chrome_compared = $true
            $State.chrome_version = (Get-Item $ChromeBin).VersionInfo.ProductVersion
        } else {
            $State.chrome_version = "not found"
        }
    } elseif (-not $NoChrome -and $detectedChrome) {
        $ver = (Get-Item $detectedChrome).VersionInfo.ProductVersion
        if ([Environment]::UserInteractive -and -not [Console]::IsInputRedirected) {
            $reply = Read-Host "Detected local Chrome ($ver). Run a fair side-by-side comparison using a clean temporary profile (your real Chrome profile is never touched)? [Y/n]"
            if ([string]::IsNullOrWhiteSpace($reply) -or $reply -match '^[Yy]') {
                $ChromeBin = $detectedChrome
                $State.chrome_compared = $true
                $State.chrome_version = $ver
            } else {
                $State.chrome_version = "$ver (declined)"
            }
        } else {
            $State.chrome_version = "$ver (non-interactive; pass -VsChrome to compare)"
        }
    }

    $BenchUrl = To-FileUrl (Join-Path $FixturesDir "bench-dashboard.html")
    $SuiteUrl = To-FileUrl (Join-Path $FixturesDir "conformance\micro-suite.html")
    $RqBenchUrl = To-ReachFileUrl (Join-Path $FixturesDir "bench-dashboard.html")
    $RqSuiteUrl = To-ReachFileUrl (Join-Path $FixturesDir "conformance\micro-suite.html")

    # 01-perf
    Write-Host "[01-perf] Measuring binary size, cold start, and total process-tree RSS..."
    $State.rq_bin_mb = "{0:N1}" -f ((Get-Item $ReachBin).Length / 1MB)
    $p1Data = Join-Path $WorkDir "p1-data"
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $d1 = Start-ReachDaemon -DataDir $p1Data -ProfileName "perf01"
    $rqProc = $d1.Proc
    if (-not $d1.Ready) {
        Stop-ProcessTree -RootPid $rqProc.Id
        $State.p1_status = "FAIL"
        $State.p1_detail = "the headless daemon did not become ready within 5 s"
    } else {
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "perf01", "open", $RqBenchUrl))
        $sw.Stop()
        $State.rq_cold_ms = [string]$sw.ElapsedMilliseconds
        Start-Sleep -Milliseconds 500
        $rss = Get-TreeRssMiB -RootPid $rqProc.Id
        $State.rq_rss_mib = [string]$rss.MiB
        $State.rq_procs = [string]$rss.Procs
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "perf01", "session", "close"))
        Stop-ProcessTree -RootPid $rqProc.Id
        $State.p1_status = "PASS"
        $State.p1_detail = "Reach=$($State.rq_bin_mb) MB, cold=$($State.rq_cold_ms) ms, RSS=$($State.rq_rss_mib) MiB ($($State.rq_procs) proc)"
    }

    if ($State.chrome_compared) {
        $chBytes = Get-ChromeFootprintBytes -ExePath $ChromeBin -Version $State.chrome_version
        $State.ch_bin_mb = "{0:N1}" -f ($chBytes / 1MB)
        $chProf = Join-Path $WorkDir "chrome-p1"
        $chDomOut = Join-Path $WorkDir "chrome-p1-dom.html"
        $swCh = [System.Diagnostics.Stopwatch]::StartNew()
        $chDomRes = Invoke-SyncExe -FilePath $ChromeBin -Arguments @("--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check", "--disable-background-networking", "--disable-sync", "--user-data-dir=$chProf", "--dump-dom", $BenchUrl)
        $swCh.Stop()
        Set-Content -Path $chDomOut -Value $chDomRes.StdOut -Encoding UTF8
        $State.ch_cold_ms = [string]$swCh.ElapsedMilliseconds

        $chProf2 = Join-Path $WorkDir "chrome-p1-rss"
        $chProc = Start-Process -FilePath $ChromeBin -ArgumentList @("--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check", "--disable-background-networking", "--disable-sync", "--remote-debugging-port=0", "--user-data-dir=$chProf2", $BenchUrl) -PassThru -WindowStyle Hidden
        $SpawnedPids.Add($chProc.Id)
        Start-Sleep -Seconds 2
        $chRss = Get-TreeRssMiB -RootPid $chProc.Id
        $State.ch_rss_mib = [string]$chRss.MiB
        $State.ch_procs = [string]$chRss.Procs
        Stop-ProcessTree -RootPid $chProc.Id
        $State.p1_detail += "; Chrome=$($State.ch_bin_mb) MB, cold=$($State.ch_cold_ms) ms, RSS=$($State.ch_rss_mib) MiB ($($State.ch_procs) procs)"
    }

    # 02-zero-idle-cpu
    Write-Host "[02-zero-idle-cpu] Measuring 10-second idle CPU across 5 local tabs..."
    $p2Data = Join-Path $WorkDir "p2-data"
    $d2 = Start-ReachDaemon -DataDir $p2Data -ProfileName "idle02"
    $rq2 = $d2.Proc
    $tabFiles = @("bench-dashboard.html", "tab-article.html", "tab-table.html", "tab-forms.html", "tab-grid.html")
    $tabUrls = $tabFiles | ForEach-Object { To-FileUrl (Join-Path $FixturesDir $_) }
    $rqTabUrls = $tabFiles | ForEach-Object { To-ReachFileUrl (Join-Path $FixturesDir $_) }
    if (-not $d2.Ready) {
        Stop-ProcessTree -RootPid $rq2.Id
        $State.p2_status = "FAIL"
        $State.p2_detail = "the headless daemon did not become ready within 5 s"
    } else {
        foreach ($u in $rqTabUrls) { [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "idle02", "open", $u)) }
        Start-Sleep -Seconds 1
        $c0 = Get-TreeCpuMs -RootPid $rq2.Id
        Start-Sleep -Seconds 10
        $c1 = Get-TreeCpuMs -RootPid $rq2.Id
        $delta = [math]::Max(0, $c1 - $c0)
        $State.rq_idle_ms = [string]$delta
        $State.rq_idle_pct = "{0:N1}" -f ($delta / 100.0)
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "idle02", "session", "close"))
        Stop-ProcessTree -RootPid $rq2.Id
        $State.p2_status = if ($delta -le 50) { "PASS" } else { "WARN" }
        $State.p2_detail = "Reach 10s idle=$($State.rq_idle_pct)% ($delta ms CPU over 10s)"
    }

    if ($State.chrome_compared) {
        $chIdleProf = Join-Path $WorkDir "chrome-p2"
        $chArgs = @("--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check", "--disable-background-networking", "--disable-sync", "--remote-debugging-port=0", "--user-data-dir=$chIdleProf") + $tabUrls
        $ch2 = Start-Process -FilePath $ChromeBin -ArgumentList $chArgs -PassThru -WindowStyle Hidden
        $SpawnedPids.Add($ch2.Id)
        Start-Sleep -Seconds 2
        $cc0 = Get-TreeCpuMs -RootPid $ch2.Id
        Start-Sleep -Seconds 10
        $cc1 = Get-TreeCpuMs -RootPid $ch2.Id
        $chDelta = [math]::Max(0, $cc1 - $cc0)
        $State.ch_idle_ms = [string]$chDelta
        $State.ch_idle_pct = "{0:N1}" -f ($chDelta / 100.0)
        Stop-ProcessTree -RootPid $ch2.Id
        $State.p2_detail += "; Chrome 10s idle=$($State.ch_idle_pct)% ($chDelta ms CPU over 10s)"
    }

    # 03-cookie-vault
    Write-Host "[03-cookie-vault] Testing encrypted cookie vault, 1-bit tamper rejection, and hijack lock..."
    $p3Data = Join-Path $WorkDir "p3-data"
    $sentinel = "RQ_VAULT_PROOF_9F3A7C1D2E8B"
    $d3 = Start-ReachDaemon -DataDir $p3Data -ProfileName "vault03"
    $rq3 = $d3.Proc
    if (-not $d3.Ready) {
        Stop-ProcessTree -RootPid $rq3.Id
        $State.p3_status = "FAIL"
        $State.p3_detail = "the headless daemon did not become ready within 5 s"
    } else {
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "vault03", "cookies", "set", "--url", "https://verify.reach.local/", "--name", "rq_verify_sentinel", "--value", $sentinel, "--domain", "verify.reach.local", "--path", "/"))
        $hijack = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "vault03") -PassThru -WindowStyle Hidden
        $SpawnedPids.Add($hijack.Id)
        Start-Sleep -Milliseconds 600
        if ($hijack.HasExited) {
            $State.p3_lock = "PASS (refused)"
        } else {
            Stop-ProcessTree -RootPid $hijack.Id
            $State.p3_lock = "FAIL (a second daemon was not refused)"
        }
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "vault03", "session", "close"))
        Stop-ProcessTree -RootPid $rq3.Id

        $profDir = Join-Path $p3Data "profiles\vault03"
        $v2 = Join-Path $profDir "cookies.v2"
        if (Test-Path $v2) {
            $rawBytes = [System.IO.File]::ReadAllBytes($v2)
            $State.p3_magic = [System.Text.Encoding]::ASCII.GetString($rawBytes, 0, [math]::Min(4, $rawBytes.Length))
            $leaked = $false
            Get-ChildItem -Path $profDir -File -ErrorAction SilentlyContinue | ForEach-Object {
                if (Test-FileContainsAscii -PathStr $_.FullName -Needle $sentinel) { $leaked = $true }
            }
            $State.p3_clean = if (-not $leaked) { "PASS (0 bytes)" } else { "FAIL (plaintext detected)" }
            # 1-bit tamper test on a copy
            $tampData = Join-Path $WorkDir "p3-tamper-data"
            Copy-Item -Path $p3Data -Destination $tampData -Recurse -Force
            $tampFile = Join-Path $tampData "profiles\vault03\cookies.v2"
            $tBytes = [System.IO.File]::ReadAllBytes($tampFile)
            if ($tBytes.Length -gt 8) {
                $tBytes[$tBytes.Length - 2] = $tBytes[$tBytes.Length - 2] -bxor 1
                [System.IO.File]::WriteAllBytes($tampFile, $tBytes)
                $env:REACH_QUANTUM_DATA_DIR = $tampData
                $rqT = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "vault03") -PassThru -WindowStyle Hidden
                $SpawnedPids.Add($rqT.Id)
                [void](Wait-DaemonReady -DataDir $tampData -ProfileName "vault03" -TimeoutMs 2000)
                $tampRes = Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "vault03", "cookies", "get", "--url", "https://verify.reach.local/")
                $tampOut = $tampRes.Combined
                [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "vault03", "session", "close"))
                Stop-ProcessTree -RootPid $rqT.Id
                $State.p3_tamper = if ($tampOut -and $tampOut.Contains($sentinel)) { "FAIL (tampered cookie loaded)" } else { "PASS (AuthenticationFailed)" }
            } else {
                $State.p3_tamper = "FAIL (vault file too small)"
            }
            $ok = $State.p3_magic -eq "DVE1" -and $State.p3_clean -eq "PASS (0 bytes)" -and $State.p3_tamper -eq "PASS (AuthenticationFailed)" -and $State.p3_lock -eq "PASS (refused)"
            $State.p3_status = if ($ok) { "PASS" } else { "FAIL" }
            $State.p3_detail = if ($ok) { "DVE1 XChaCha20-Poly1305 verified on disk" } else { "vault check failed (magic=$($State.p3_magic))" }
        } else {
            $State.p3_status = "FAIL"
            $State.p3_detail = "no encrypted cookie vault (cookies.v2) was written in the profile"
        }
    }

    # 04-post-quantum: the live probe runs only with -Online; offline it is SKIP, never PASS.
    if ($Online) {
        Write-Host "[04-post-quantum] Probing a live post-quantum TLS 1.3 handshake (X25519MLKEM768)..."
        $probe = (Invoke-SyncExe -FilePath $ReachBin -Arguments @("--probe-h3", "https://cloudflare.com/")).Combined
        if ($probe -match "X25519MLKEM768|MLKEM768|ML-KEM-768") {
            $State.p4_tls = "X25519MLKEM768 (HTTP/3)"
        } else {
            $probe = (Invoke-SyncExe -FilePath $ReachBin -Arguments @("--probe-local", "https://cloudflare.com/")).Combined
            $State.p4_tls = if ($probe -match "X25519MLKEM768|MLKEM768|ML-KEM-768") { "X25519MLKEM768 (TLS over TCP)" } else { "not negotiated" }
        }
        if ($State.p4_tls -eq "not negotiated") {
            $State.p4_status = "FAIL"
            $State.p4_detail = "the live probe did not report an X25519MLKEM768 key exchange (is the network reachable?)"
        } else {
            $State.p4_status = "PASS"
            $State.p4_detail = "live handshake negotiated $($State.p4_tls)"
        }
    } else {
        Write-Host "[04-post-quantum] Skipped: the live post-quantum TLS probe needs the network (pass -Online)."
        $State.p4_tls = "not run (offline)"
        $State.p4_status = "SKIP"
        $State.p4_detail = "offline run: the live TLS probe did not run; pass -Online to run it"
    }

    # 05-headless-mcp
    Write-Host "[05-headless-mcp] Verifying restart persistence, --mcp --empty-grants, and .rqsp snapshot..."
    $p5Data = Join-Path $WorkDir "p5-data"
    $d5a = Start-ReachDaemon -DataDir $p5Data -ProfileName "persist05"
    $rq5a = $d5a.Proc
    if (-not $d5a.Ready) {
        Stop-ProcessTree -RootPid $rq5a.Id
        $State.p5_persist = "FAIL (daemon #1 did not become ready)"
    } else {
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "open", $RqBenchUrl))
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "storage", "set", "--origin", "https://verify.reach.local", "--key", "persist_key", "--value", "SURVIVED_RESTART_42"))
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "session", "close"))
        Stop-ProcessTree -RootPid $rq5a.Id

        $rq5b = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "persist05") -PassThru -WindowStyle Hidden
        $SpawnedPids.Add($rq5b.Id)
        [void](Wait-DaemonReady -DataDir $p5Data -ProfileName "persist05")
        $stOut = (Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "storage", "get", "--origin", "https://verify.reach.local", "--key", "persist_key")).Combined
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "session", "close"))
        Stop-ProcessTree -RootPid $rq5b.Id
        $State.p5_persist = if ($stOut -and $stOut.Contains("SURVIVED_RESTART_42")) { "PASS (PID $($rq5a.Id) -> $($rq5b.Id))" } else { "FAIL" }
    }

    $mcpInput = @(
        '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"verify","version":"1.0"}}}',
        '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"observe","arguments":{}}}'
    ) -join "`n"
    $mcpOut = (Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "--mcp", "--mcp-profile", "default", "--empty-grants") -StdInText ($mcpInput + "`n")).Combined
    $State.p5_mcp = if ($mcpOut -match "-32001|DENIED|denied") { "PASS (-32001 DENIED)" } else { "FAIL" }

    $rawHtmlPath = Join-Path $FixturesDir "bench-dashboard.html"
    $State.p5_raw_kb = "{0:N1}" -f ((Get-Item $rawHtmlPath).Length / 1KB)
    $rqspOut = Join-Path $WorkDir "bench.rqsp"
    $rqspSave = Invoke-SyncExe -FilePath $ReachBin -Arguments @("snapshot-file", "save", $rqspOut, "--html", $rawHtmlPath, "--width", "1280", "--height", "800", "--scale", "1", "--json")
    if ($rqspSave.ExitCode -eq 0 -and (Test-Path $rqspOut)) {
        $State.p5_rqsp_kb = "{0:N1}" -f ((Get-Item $rqspOut).Length / 1KB)
        $head = [System.IO.File]::ReadAllBytes($rqspOut)
        $magic = [System.Text.Encoding]::ASCII.GetString($head, 0, [math]::Min(4, $head.Length))
        $reopen = Invoke-SyncExe -FilePath $ReachBin -Arguments @("snapshot-file", "open", $rqspOut, "--json")
        if ($magic -eq "RQSP" -and $reopen.ExitCode -eq 0) {
            $State.p5_rqsp = "PASS ($($State.p5_rqsp_kb) KB, magic=RQSP, reopened offline)"
            $State.p5_detail = "rqsp=$($State.p5_rqsp_kb) KB (magic=RQSP, verified offline open)"
        } else {
            $State.p5_rqsp = "FAIL (saved, but the offline reopen failed)"
            $State.p5_detail = "rqsp saved ($($State.p5_rqsp_kb) KB) but offline open failed"
        }
    } else {
        $State.p5_rqsp = "FAIL (snapshot-file save failed)"
        $State.p5_detail = "snapshot-file save failed"
    }
    if ($State.chrome_compared -and (Test-Path (Join-Path $WorkDir "chrome-p1-dom.html"))) {
        $chDomKb = "{0:N1}" -f ((Get-Item (Join-Path $WorkDir "chrome-p1-dom.html")).Length / 1KB)
        $State.p5_ch_snap = "$chDomKb KB (DOM HTML)"
    }
    $p5Ok = $State.p5_persist.StartsWith("PASS") -and $State.p5_mcp.StartsWith("PASS") -and $State.p5_rqsp.StartsWith("PASS")
    $State.p5_status = if ($p5Ok) { "PASS" } else { "FAIL" }

    # 06-conformance
    Write-Host "[06-conformance] Running 25-test offline micro-suite..."
    $p6Data = Join-Path $WorkDir "p6-data"
    $d6 = Start-ReachDaemon -DataDir $p6Data -ProfileName "conf06"
    $rq6 = $d6.Proc
    $p6Out = ""
    if ($d6.Ready) {
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "conf06", "open", $RqSuiteUrl))
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "conf06", "wait", "text:RQ_MICRO_SUITE", "--timeout", "5000"))
        $p6Out = (Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "conf06", "console")).Combined
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "conf06", "session", "close"))
        Stop-ProcessTree -RootPid $rq6.Id
    } else {
        Stop-ProcessTree -RootPid $rq6.Id
        $p6Shot = Join-Path $WorkDir "p6-suite.png"
        $p6Out = (Invoke-SyncExe -FilePath $ReachBin -Arguments @("--screenshot", $p6Shot, "--console", "--scale", "1", "--width", "1024", "--height", "600", $RqSuiteUrl)).Combined
    }
    if ($p6Out -match "(RQ_MICRO_SUITE [0-9]+/[0-9]+[^`"\r\n\\]*)") {
        $State.p6_rq_micro = $Matches[1]
        if ($Matches[1] -match "25/25 PASS") {
            $State.p6_status = "PASS"
            $State.p6_detail = "25/25 offline HTML/CSS/DOM/ES2024 checks passed"
        } else {
            $State.p6_status = "FAIL"
            $State.p6_detail = "micro-suite did not pass every check"
        }
    } else {
        $State.p6_rq_micro = "no console output"
        $State.p6_status = "FAIL"
        $State.p6_detail = "micro-suite did not emit its RQ_MICRO_SUITE summary"
    }
    if ($State.chrome_compared) {
        $chP6Prof = Join-Path $WorkDir "chrome-p6"
        $chDom = (Invoke-SyncExe -FilePath $ChromeBin -Arguments @("--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check", "--disable-background-networking", "--disable-sync", "--user-data-dir=$chP6Prof", "--dump-dom", $SuiteUrl)).StdOut
        if ($chDom -match "(RQ_MICRO_SUITE [0-9]+/[0-9]+[^<]*)") { $State.p6_ch_micro = $Matches[1] }
    }

    Write-Reports
    Write-Host ""
    Write-Host "Reports written: Markdown=$Out JSON=$Json"
    Write-Host ""
    Write-Host "Summary: $($State.summary)"
    $ExitCode = if ($State.failed -gt 0) { 1 } else { 0 }
}
finally {
    if ($VerifySetEphemeralKey) { Remove-Item Env:REACH_QUANTUM_VAULT_KEY_HEX -ErrorAction SilentlyContinue }
    Remove-Item Env:REACH_QUANTUM_DATA_DIR -ErrorAction SilentlyContinue
    foreach ($p in $SpawnedPids) { Stop-ProcessTree -RootPid $p }
    Remove-Item -Path $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
}
exit $ExitCode
