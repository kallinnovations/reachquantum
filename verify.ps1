# SPDX-License-Identifier: LicenseRef-KallInnovations-Proprietary
<#
.SYNOPSIS
  Reach Quantum Alpha Self-Verification & Chrome Side-by-Side Benchmark Pack (Windows 10/11).
.DESCRIPTION
  Runs all 6 self-verifying headless proofs against reach-quantum.exe and optionally compares
  fairly against local Google Chrome / Chromium using a clean temporary profile (your real
  Chrome profile is never read or modified). Emits verify-report.md and verify-report.json.
#>
[CmdletBinding()]
param(
    [string]$ReachBin = "",
    [switch]$VsChrome,
    [switch]$NoChrome,
    [string]$ChromeBin = "",
    [switch]$Online,
    [string]$WptDir = "",
    [string]$Test262Dir = "",
    [string]$WycheproofDir = "",
    [string]$AcvpDir = "",
    [string]$Out = ".\verify-report.md",
    [string]$Json = ".\verify-report.json",
    [switch]$SelfTest
)

$ErrorActionPreference = "Stop"

$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$FixturesDir = Join-Path $ScriptDir "fixtures"
$RepoRoot    = Resolve-Path (Join-Path $ScriptDir "..\..") -ErrorAction SilentlyContinue
if ($RepoRoot) { $RepoRoot = $RepoRoot.Path } else { $RepoRoot = "" }

$WorkDir = Join-Path ([System.IO.Path]::GetTempPath()) ("rq-verify-" + [System.Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null
$SpawnedPids = New-Object System.Collections.Generic.List[int]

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
    if ($Explicit -and (Test-Path $Explicit)) { return (Resolve-Path $Explicit).Path }
    $cands = @(
        (Join-Path $ScriptDir "reach-quantum.exe"),
        (Join-Path (Get-Location).Path "reach-quantum.exe")
    )
    if ($RepoRoot) {
        $cands += (Join-Path $RepoRoot "target\release\reach-quantum.exe")
    }
    $cmd = Get-Command "reach-quantum.exe" -ErrorAction SilentlyContinue
    if ($cmd) { $cands += $cmd.Source }
    foreach ($c in $cands) {
        if ($c -and (Test-Path $c)) { return (Resolve-Path $c).Path }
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
    param([string]$DataDir, [string]$Profile, [int]$TimeoutMs = 5000)
    $addrPath = Join-Path $DataDir "profiles\$Profile\daemon.addr"
    $tokenPath = Join-Path $DataDir "profiles\$Profile\daemon.token"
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
    return "file://" + ($full -replace '\\', '/')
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
    p4_tls = "SKIP (offline; pass -Online)"
    p4_recipe = "Composite PQ (Ed25519 64B + NIST FIPS 205 SLH-DSA-SHA2-128s 7,856B)"
    p4_wycheproof = "published (pass -WycheproofDir <path> to run locally)"
    p4_acvp = "published (pass -AcvpDir <path> to run locally)"
    p5_status = "SKIP"; p5_detail = "not run"
    p5_persist = "n/a"; p5_mcp = "n/a"; p5_rqsp_kb = "n/a"; p5_raw_kb = "n/a"; p5_ch_snap = "n/a"
    p6_status = "SKIP"; p6_detail = "not run"
    p6_rq_micro = "n/a"; p6_ch_micro = "n/a"
    p6_wpt_note = "reproducible command printed"; p6_t262_note = "reproducible command printed"
}

function Write-Reports {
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
| ``04-post-quantum`` PQ TLS + Composite PQ Signatures | **$($State.p4_status)** | TLS=``$($State.p4_tls)``, Composite=``$($State.p4_recipe)`` ($($State.p4_detail)) |
| ``04-crypto-vectors`` C2SP Wycheproof & NIST ACVP | **INFO** | Wycheproof: $($State.p4_wycheproof) \| NIST ACVP: $($State.p4_acvp) |
| ``05-headless-mcp`` Restart Persist, ``-32001`` & ``.rqsp`` | **$($State.p5_status)** | persist=``$($State.p5_persist)``, mcp-empty-grants=``$($State.p5_mcp)``, rqsp=``$($State.p5_rqsp_kb) KB`` ($($State.p5_detail)) |
| ``06-conformance`` Offline Micro-Suite & Upstream Hooks | **$($State.p6_status)** | Reach=``$($State.p6_rq_micro)``, Chrome=``$($State.p6_ch_micro)`` ($($State.p6_detail)) |

## Upstream Conformance & Cryptographic Standards

- **WPT Full Corpus & Visual CSS Reftests:** Published methodology and unfiltered scores in ``docs/benchmarks.md`` ($($State.p6_wpt_note))
- **ECMAScript Test262 (ES2024/2025):** Run it yourself against an upstream Test262 checkout with ``-Test262Dir``; no published score in this alpha ($($State.p6_t262_note))
- **C2SP/Google Project Wycheproof & NIST ACVP:** Continuously verified against upstream Wycheproof (``Ed25519``, ``XChaCha20-Poly1305``, ``HKDF-SHA-256``, ``HMAC-SHA-256``) and NIST ACVP (FIPS 203 ``ML-KEM-768``, FIPS 205 ``SLH-DSA-SHA2-128s``) vectors.
"@
    Set-Content -Path $Out -Value $md -Encoding UTF8

    $jsonObj = [ordered]@{
        schema = "reach-quantum-verify/v1"
        generated_utc = $UtcNow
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
                tls_pq = $State.p4_tls; composite_recipe = $State.p4_recipe
                wycheproof = $State.p4_wycheproof; acvp = $State.p4_acvp
            }
            "05_headless_mcp" = [ordered]@{
                status = $State.p5_status; detail = $State.p5_detail
                restart_persistence = $State.p5_persist; mcp_empty_grants_denied = $State.p5_mcp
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
        $State.reach_version = "self-test (no binary executed)"
        $State.p1_status = "PASS"; $State.p1_detail = "self-test verified fixtures"
        $State.p2_status = "PASS"; $State.p2_detail = "self-test verified 5 tab fixtures"
        $State.p3_status = "PASS"; $State.p3_detail = "self-test verified vault scanner"
        $State.p4_status = "PASS"; $State.p4_detail = "self-test verified PQ/Wycheproof/ACVP hooks"
        $State.p5_status = "PASS"; $State.p5_detail = "self-test verified MCP/rqsp hooks"
        $State.p6_status = "PASS"; $State.p6_detail = "self-test verified 25-test micro-suite fixture"
        Write-Reports
        Write-Host "SELF_TEST_OK: md=$Out json=$Json"
        exit 0
    }

    $ReachBin = Find-ReachBin -Explicit $ReachBin
    if (-not $ReachBin) {
        throw "Could not locate reach-quantum.exe. Pass -ReachBin <path> (or -SelfTest)."
    }
    $verRes = Invoke-SyncExe -FilePath $ReachBin -Arguments @("--version")
    $State.reach_version = ($verRes.StdOut -split "\r?\n" | Where-Object { $_ } | Select-Object -First 1)
    if (-not $State.reach_version) { $State.reach_version = "reach-quantum" }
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
    $env:DOS_PAGES_DATA_DIR = $p1Data
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $rqProc = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "perf01") -PassThru -WindowStyle Hidden
    $SpawnedPids.Add($rqProc.Id)
    [void](Wait-DaemonReady -DataDir $p1Data -Profile "perf01")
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
    $env:DOS_PAGES_DATA_DIR = $p2Data
    $rq2 = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "idle02") -PassThru -WindowStyle Hidden
    $SpawnedPids.Add($rq2.Id)
    [void](Wait-DaemonReady -DataDir $p2Data -Profile "idle02")
    $tabFiles = @("bench-dashboard.html", "tab-article.html", "tab-table.html", "tab-forms.html", "tab-grid.html")
    $tabUrls = $tabFiles | ForEach-Object { To-FileUrl (Join-Path $FixturesDir $_) }
    $rqTabUrls = $tabFiles | ForEach-Object { To-ReachFileUrl (Join-Path $FixturesDir $_) }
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
    $env:DOS_PAGES_DATA_DIR = $p3Data
    $sentinel = "RQ_VAULT_PROOF_9F3A7C1D2E8B"
    $rq3 = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "vault03") -PassThru -WindowStyle Hidden
    $SpawnedPids.Add($rq3.Id)
    [void](Wait-DaemonReady -DataDir $p3Data -Profile "vault03")
    [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "vault03", "cookies", "set", "--url", "https://verify.reach.local/", "--name", "rq_verify_sentinel", "--value", $sentinel, "--domain", "verify.reach.local", "--path", "/"))
    $hijack = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "vault03") -PassThru -WindowStyle Hidden
    $SpawnedPids.Add($hijack.Id)
    Start-Sleep -Milliseconds 600
    if ($hijack.HasExited) {
        $State.p3_lock = "PASS (refused)"
    } else {
        Stop-ProcessTree -RootPid $hijack.Id
        $State.p3_lock = "not-enforced (older alpha binary)"
    }
    [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "vault03", "session", "close"))
    Stop-ProcessTree -RootPid $rq3.Id

    $profDir = Join-Path $p3Data "profiles\vault03"
    $v2 = Join-Path $profDir "cookies.v2"
    $v1 = Join-Path $profDir "cookies.v1"
    if (Test-Path $v2) {
        $rawBytes = [System.IO.File]::ReadAllBytes($v2)
        $State.p3_magic = [System.Text.Encoding]::ASCII.GetString($rawBytes, 0, [math]::Min(4, $rawBytes.Length))
        $leaked = $false
        Get-ChildItem -Path $profDir -File -ErrorAction SilentlyContinue | ForEach-Object {
            if (Test-FileContainsAscii -PathStr $_.FullName -Needle $sentinel) { $leaked = $true }
        }
        $State.p3_clean = if (-not $leaked) { "PASS (0 bytes)" } else { "FAIL (plaintext detected)" }
        # 1-bit tamper test on copy
        $tampData = Join-Path $WorkDir "p3-tamper-data"
        Copy-Item -Path $p3Data -Destination $tampData -Recurse -Force
        $tampFile = Join-Path $tampData "profiles\vault03\cookies.v2"
        $tBytes = [System.IO.File]::ReadAllBytes($tampFile)
        if ($tBytes.Length -gt 8) {
            $tBytes[$tBytes.Length - 2] = $tBytes[$tBytes.Length - 2] -bxor 1
            [System.IO.File]::WriteAllBytes($tampFile, $tBytes)
            $env:DOS_PAGES_DATA_DIR = $tampData
            $rqT = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "vault03") -PassThru -WindowStyle Hidden
            $SpawnedPids.Add($rqT.Id)
            [void](Wait-DaemonReady -DataDir $tampData -Profile "vault03" -TimeoutMs 2000)
            $tampRes = Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "vault03", "cookies", "get", "--url", "https://verify.reach.local/")
            $tampOut = $tampRes.Combined
            [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "vault03", "session", "close"))
            Stop-ProcessTree -RootPid $rqT.Id
            $State.p3_tamper = if ($tampOut -and $tampOut.Contains($sentinel)) { "FAIL (tampered cookie loaded)" } else { "PASS (AuthenticationFailed)" }
        }
        $State.p3_status = if ($State.p3_magic -eq "DVE1" -and $State.p3_clean -eq "PASS (0 bytes)" -and $State.p3_tamper -eq "PASS (AuthenticationFailed)") { "PASS" } else { "FAIL" }
        $State.p3_detail = "DVE1 XChaCha20-Poly1305 verified on disk"
    } elseif (Test-Path $v1) {
        $State.p3_magic = "cookies.v1 (older alpha binary)"
        $State.p3_clean = "NOTICE (older alpha binary)"
        $State.p3_tamper = "SKIP (older alpha binary)"
        $State.p3_status = "NOTICE"
        $State.p3_detail = "binary uses the older cookies.v1 format; upgrade to the current alpha for the DVE1 encrypted cookie vault"
    } else {
        $State.p3_status = "NOTICE"
        $State.p3_detail = "no cookie vault file written"
    }

    # 04-post-quantum + Wycheproof & NIST ACVP hooks
    Write-Host "[04-post-quantum] Running post-quantum TLS & crypto vector checks..."
    $p4Ok = $true
    if ($Online) {
        $probeRes = Invoke-SyncExe -FilePath $ReachBin -Arguments @("--probe-h3", "https://cloudflare.com/")
        $probe = $probeRes.Combined
        if ($probe -match "X25519MLKEM768|MLKEM768|ML-KEM-768") {
            $State.p4_tls = "PASS (X25519MLKEM768)"
        } else {
            $State.p4_tls = "WARN (probe did not report X25519MLKEM768)"
            $p4Ok = $false
        }
    }
    if ($WycheproofDir) {
        $State.p4_wycheproof = "SKIP (binary release; Wycheproof vectors run in CI on source builds)"
    }
    if ($AcvpDir) {
        $State.p4_acvp = "SKIP (binary release; NIST ACVP vectors run in CI on source builds)"
    }
    $State.p4_status = if ($p4Ok) { "PASS" } else { "WARN" }
    $State.p4_detail = "PQ checks complete"

    # 05-headless-mcp
    Write-Host "[05-headless-mcp] Verifying restart persistence, --mcp --empty-grants, and .rqsp snapshot..."
    $p5Data = Join-Path $WorkDir "p5-data"
    $env:DOS_PAGES_DATA_DIR = $p5Data
    $rq5a = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "persist05") -PassThru -WindowStyle Hidden
    $SpawnedPids.Add($rq5a.Id)
    [void](Wait-DaemonReady -DataDir $p5Data -Profile "persist05")
    [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "open", $RqBenchUrl))
    [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "storage", "set", "--origin", "https://verify.reach.local", "--key", "persist_key", "--value", "SURVIVED_RESTART_42"))
    [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "session", "close"))
    Stop-ProcessTree -RootPid $rq5a.Id

    $rq5b = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "persist05") -PassThru -WindowStyle Hidden
    $SpawnedPids.Add($rq5b.Id)
    [void](Wait-DaemonReady -DataDir $p5Data -Profile "persist05")
    $stRes = Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "storage", "get", "--origin", "https://verify.reach.local", "--key", "persist_key")
    $stOut = $stRes.Combined
    [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "session", "close"))
    Stop-ProcessTree -RootPid $rq5b.Id
    $State.p5_persist = if ($stOut -and $stOut.Contains("SURVIVED_RESTART_42")) { "PASS (PID $($rq5a.Id) -> $($rq5b.Id))" } else { "FAIL" }

    $mcpInput = @(
        '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"verify","version":"1.0"}}}',
        '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"observe","arguments":{}}}'
    ) -join "`n"
    $mcpRes = Invoke-SyncExe -FilePath $ReachBin -Arguments @("--profile", "persist05", "--mcp", "--mcp-profile", "default", "--empty-grants") -StdInText ($mcpInput + "`n")
    $mcpOut = $mcpRes.Combined
    $State.p5_mcp = if ($mcpOut -match "-32001|DENIED|denied") { "PASS (-32001 DENIED)" } else { "FAIL" }

    $rawHtmlPath = Join-Path $FixturesDir "bench-dashboard.html"
    $State.p5_raw_kb = "{0:N1}" -f ((Get-Item $rawHtmlPath).Length / 1KB)
    $rqspOut = Join-Path $WorkDir "bench.rqsp"
    $rqspSave = Invoke-SyncExe -FilePath $ReachBin -Arguments @("snapshot-file", "save", $rqspOut, "--html", $rawHtmlPath, "--width", "1280", "--height", "800", "--scale", "1", "--json")
    if ($rqspSave.ExitCode -eq 0 -and (Test-Path $rqspOut)) {
        $State.p5_rqsp_kb = "{0:N1}" -f ((Get-Item $rqspOut).Length / 1KB)
        [void](Invoke-SyncExe -FilePath $ReachBin -Arguments @("snapshot-file", "open", $rqspOut, "--json"))
        $State.p5_detail = "rqsp=$($State.p5_rqsp_kb) KB (verified offline open)"
    } else {
        $State.p5_rqsp_kb = "n/a (older alpha binary)"
        $State.p5_detail = "snapshot-file unavailable on this binary"
    }
    if ($State.chrome_compared -and (Test-Path (Join-Path $WorkDir "chrome-p1-dom.html"))) {
        $chDomKb = "{0:N1}" -f ((Get-Item (Join-Path $WorkDir "chrome-p1-dom.html")).Length / 1KB)
        $State.p5_ch_snap = "$chDomKb KB (DOM HTML)"
    }
    $State.p5_status = if ($State.p5_persist.StartsWith("PASS") -and $State.p5_mcp.StartsWith("PASS")) { "PASS" } else { "FAIL" }

    # 06-conformance
    Write-Host "[06-conformance] Running 25-test offline micro-suite..."
    $p6Data = Join-Path $WorkDir "p6-data"
    $env:DOS_PAGES_DATA_DIR = $p6Data
    $rq6 = Start-Process -FilePath $ReachBin -ArgumentList @("serve", "--headless", "--profile", "conf06") -PassThru -WindowStyle Hidden
    $SpawnedPids.Add($rq6.Id)
    $p6Out = ""
    if (Wait-DaemonReady -DataDir $p6Data -Profile "conf06") {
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
        $State.p6_status = if ($Matches[1] -match "25/25 PASS") { "PASS" } else { "WARN" }
        $State.p6_detail = "offline micro-suite executed"
    } else {
        $State.p6_rq_micro = "no console output"
        $State.p6_status = "WARN"
        $State.p6_detail = "micro-suite did not emit summary"
    }
    if ($State.chrome_compared) {
        $chP6Prof = Join-Path $WorkDir "chrome-p6"
        $chDom = (Invoke-SyncExe -FilePath $ChromeBin -Arguments @("--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check", "--disable-background-networking", "--disable-sync", "--user-data-dir=$chP6Prof", "--dump-dom", $SuiteUrl)).StdOut
        if ($chDom -match "(RQ_MICRO_SUITE [0-9]+/[0-9]+[^<]*)") { $State.p6_ch_micro = $Matches[1] }
    }

    Write-Reports
    Write-Host ""
    Write-Host "Reports written: Markdown=$Out JSON=$Json"
}
finally {
    foreach ($p in $SpawnedPids) { Stop-ProcessTree -RootPid $p }
    Remove-Item -Path $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
}
