<#
.SYNOPSIS
  AI Showdown release gate: the whole pre-merge / pre-release check, in this checkout.

.DESCRIPTION
  Runs, only through godot-q (at most 2 Godot jobs machine-wide, low priority); steps 5 and
  6 run side by side, the others one after another:
    1. import            --import twice (the first one's missing-.godot noise is ignored)
    2. build_movesets    tools/build_movesets.gd       (writes data/kits/, data/moves/)
    3. build_roster      tools/build_showdown_roster.gd (reads the kits; writes data/characters/, data/moves/)
    4. data_clean        `git status --porcelain -- data` must be empty: the committed data
                         matches its generators
    5. tests             sim_test, supers_test and moves_test (in two halves), replay_test, training_test, stages_test and data_test must each print
                         "0 failure(s)"
    6. playthrough       tools/playthrough_all_modes.gd must exit 0
    7. captures          tools/capture_screens.gd, windowed (needs a GPU; skip with -SkipCaptures)
  A step fails on a nonzero exit, on a "SCRIPT ERROR" / "Parse Error" in its log, or on its
  own check. Later steps still run, so one run shows everything. Full logs go to a temp
  folder; the summary prints each step's result, time and log path. Exit code 1 on any
  failure.

  The captures overwrite the tracked JPGs in docs/review/qa/. They are copied into the log
  folder, and if docs/review/qa/ was clean before, the tracked files are restored afterwards
  (the gate leaves the tree as it found it). Pass -KeepCaptures to leave the new JPGs in
  place instead.

.EXAMPLE
  pwsh -File tools/release_gate.ps1
  pwsh -File tools/release_gate.ps1 -SkipCaptures
#>
param(
	[switch]$SkipCaptures,
	[switch]$KeepCaptures,
	[string]$LogDir = (Join-Path ([IO.Path]::GetTempPath()) ("ai_showdown_gate_" + (Get-Date -Format 'yyyyMMdd_HHmmss')))
)

$ErrorActionPreference = 'Stop'
$GodotQ = 'C:\Users\batha\.local\bin\godot-q.ps1'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).ProviderPath
# The headless renderer's harmless noise: never printed by the gate (still in the full logs).
$Noise = 'Parameter "material" is null|^\s*at: material_get_instance_shader_parameters'

if (-not (Test-Path $GodotQ)) { Write-Error "godot-q not found at $GodotQ"; exit 2 }
New-Item -ItemType Directory -Force $LogDir | Out-Null
Push-Location $Root
$results = [Collections.Generic.List[object]]::new()

function Add-Result([string]$Step, [bool]$Ok, [double]$Seconds, [string]$Log, [string]$Note = '') {
	$results.Add([pscustomobject]@{ Step = $Step; Result = $(if ($Ok) { 'OK' } else { 'FAIL' }); Seconds = [math]::Round($Seconds, 1); Note = $Note; Log = $Log })
	$color = if ($Ok) { 'Green' } else { 'Red' }
	Write-Host ("{0,-16} {1,-4} {2,7:N1}s  {3}" -f $Step, $(if ($Ok) { 'OK' } else { 'FAIL' }), $Seconds, $Note) -ForegroundColor $color
	if (-not $Ok -and $Log -and (Test-Path $Log)) {
		# The end of the log, minus the material noise and ANSI colours.
		Get-Content $Log | ForEach-Object { $_ -replace "`e\[[0-9;]*m", '' } |
			Where-Object { $_ -notmatch $Noise -and $_.Trim() -ne '' } |
			Select-Object -Last 15 | ForEach-Object { Write-Host "    | $_" -ForegroundColor DarkGray }
	}
}

## Runs godot-q with $GodotArgs, the full output into $Log. Returns [exit code, seconds].
function Invoke-Godot([string]$Log, [string[]]$GodotArgs) {
	if ($Started.ContainsKey($Log)) { # already running, see Start-Step
		$p = $Started[$Log]
		$p.WaitForExit()
		Add-Content $Log (Get-Content "$Log.err" -Raw -ErrorAction SilentlyContinue)
		return @($p.ExitCode, ($p.ExitTime - $p.StartTime).TotalSeconds)
	}
	$watch = [Diagnostics.Stopwatch]::StartNew()
	& pwsh -NoProfile -ExecutionPolicy Bypass -File $GodotQ @GodotArgs *> $Log
	$code = $LASTEXITCODE
	return @($code, $watch.Elapsed.TotalSeconds)
}

## Starts a step in the background; its Invoke-Step with the same name collects the result.
## The steps started together must not depend on each other. godot-q runs two at a time.
$Started = @{}
function Start-Step([string]$Step, [string[]]$GodotArgs) {
	$log = Join-Path $LogDir "$Step.log"
	$p = Start-Process pwsh -WindowStyle Hidden -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err" `
		-ArgumentList (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$GodotQ`"") + ($GodotArgs | ForEach-Object { "`"$_`"" }))
	$null = $p.Handle # keeps ExitCode readable after the process ends
	$Started[$log] = $p
}

## Script or parse errors in a log (none are expected in any step). Case-sensitive and
## anchored to Godot's own prefixes: sim_test prints check names like "script errors +0".
function Get-ScriptErrors([string]$Log) {
	return @(Select-String -Path $Log -CaseSensitive -Pattern '^\s*(SCRIPT ERROR:|ERROR: Parse Error|Parse Error:)' | Select-Object -First 3)
}

function Invoke-Step([string]$Step, [string[]]$GodotArgs, [scriptblock]$Check = $null) {
	$log = Join-Path $LogDir "$Step.log"
	$code, $seconds = Invoke-Godot $log $GodotArgs
	$note = ''
	$ok = $code -eq 0
	if (-not $ok) { $note = "exit code $code" }
	$errs = Get-ScriptErrors $log
	if ($ok -and $errs.Count -gt 0) { $ok = $false; $note = "script error: " + $errs[0].Line.Trim() }
	if ($ok -and $Check) {
		$why = & $Check $log
		if ($why) { $ok = $false; $note = $why }
	}
	Add-Result $Step $ok $seconds $log $note
}

Write-Host "AI Showdown release gate: $Root ($(git rev-parse --abbrev-ref HEAD) @ $(git rev-parse --short HEAD))"
Write-Host "Logs: $LogDir`n"

# 1. Import twice: the first one on a fresh checkout prints missing-.godot errors.
$code1, $s1 = Invoke-Godot (Join-Path $LogDir 'import_1.log') @('--headless', '--path', $Root, '--import')
$log = Join-Path $LogDir 'import_2.log'
$code2, $s2 = Invoke-Godot $log @('--headless', '--path', $Root, '--import')
Add-Result 'import' ($code2 -eq 0) ($s1 + $s2) $log $(if ($code2 -ne 0) { "second import exit code $code2" } else { '' })

# 2-4. The generators must reproduce the committed data exactly. Moves first: the roster
# copies each kit's moveset.
$dataBefore = @(git status --porcelain -- data)
Invoke-Step 'build_movesets' @('--headless', '--path', $Root, '-s', 'res://tools/build_movesets.gd')
Invoke-Step 'build_roster' @('--headless', '--path', $Root, '-s', 'res://tools/build_showdown_roster.gd')
$watch = [Diagnostics.Stopwatch]::StartNew()
$dataAfter = @(git status --porcelain -- data)
$dataLog = Join-Path $LogDir 'data_clean.log'
$dataAfter | Out-File $dataLog
if ($dataAfter.Count -gt 0) { git diff --stat -- data | Out-File -Append $dataLog }
$note = ''
if ($dataAfter.Count -gt 0) {
	$note = "$($dataAfter.Count) changed file(s) under data/ (generators and committed data differ)"
	if ($dataBefore.Count -gt 0) { $note += "; data/ was already dirty before the gate" }
}
Add-Result 'data_clean' ($dataAfter.Count -eq 0) $watch.Elapsed.TotalSeconds $dataLog $note

# 5-6. Regression tests and every mode end to end. Independent of each other, so they run
# side by side (the longest ones first).
$Tests = [ordered]@{
	sim_test    = @('--headless', '--path', $Root, '-s', 'res://tests/sim_test.gd')
	playthrough = @('--headless', '--path', $Root, '-s', 'res://tools/playthrough_all_modes.gd', '--', 'verbose')
	supers_1    = @('--headless', '--path', $Root, '-s', 'res://tests/supers_test.gd', '--', '1/2')
	supers_2    = @('--headless', '--path', $Root, '-s', 'res://tests/supers_test.gd', '--', '2/2')
	moves_1     = @('--headless', '--path', $Root, '-s', 'res://tests/moves_test.gd', '--', '1/2')
	moves_2     = @('--headless', '--path', $Root, '-s', 'res://tests/moves_test.gd', '--', '2/2')
	replay_test = @('--headless', '--path', $Root, '-s', 'res://tests/replay_test.gd')
	training    = @('--headless', '--path', $Root, '-s', 'res://tests/training_test.gd')
	stages      = @('--headless', '--path', $Root, '-s', 'res://tests/stages_test.gd')
	data_test   = @('--headless', '--path', $Root, '-s', 'res://tests/data_test.gd')
}
foreach ($name in $Tests.Keys) { Start-Step $name $Tests[$name]; Start-Sleep -Milliseconds 800 }
$NoFailures = {
	param($log)
	if (-not (Select-String -Path $log -Pattern '^\s*0 failure\(s\)' -Quiet)) {
		$line = Select-String -Path $log -Pattern '\d+ failure\(s\)' | Select-Object -Last 1
		return $(if ($line) { $line.Line.Trim() } else { 'no "failure(s)" line (crashed?)' })
	}
}
foreach ($name in 'sim_test', 'supers_1', 'supers_2', 'moves_1', 'moves_2', 'replay_test', 'training', 'stages', 'data_test') { Invoke-Step $name $Tests[$name] $NoFailures }

Invoke-Step 'playthrough' $Tests.playthrough {
	param($log)
	$line = Select-String -Path $log -Pattern '^PLAYTHROUGH:' | Select-Object -Last 1
	if (-not $line) { return 'no PLAYTHROUGH line (crashed?)' }
	$failed = @(Select-String -Path $log -Pattern '^MODE .*: FAIL' | ForEach-Object { $_.Line })
	if ($failed.Count -gt 0) { return $failed[0] }
}
$pt = Select-String -Path (Join-Path $LogDir 'playthrough.log') -Pattern '^PLAYTHROUGH:.*' -ErrorAction SilentlyContinue | Select-Object -Last 1
if ($pt -and $results[-1].Result -eq 'OK') { $results[-1].Note = $pt.Line.Trim() }

# 7. Screenshots of every screen, windowed (GPU renderer).
if ($SkipCaptures) {
	$results.Add([pscustomobject]@{ Step = 'captures'; Result = 'SKIP'; Seconds = 0; Note = '-SkipCaptures'; Log = '' })
	Write-Host ("{0,-16} {1,-4}" -f 'captures', 'SKIP') -ForegroundColor Yellow
} else {
	$qaDir = 'docs/review/qa'
	$qaClean = @(git status --porcelain -- $qaDir).Count -eq 0
	Invoke-Step 'captures' @('--path', $Root, '-s', 'res://tools/capture_screens.gd') {
		param($log)
		$saved = @(Select-String -Path $log -Pattern '^saved res://').Count
		if ($saved -eq 0) { return 'no screenshots saved' }
		if (Select-String -Path $log -Pattern '^no cinematic for' -Quiet) { return (Select-String -Path $log -Pattern '^no cinematic for' | Select-Object -First 1).Line }
	}
	$shots = Join-Path $LogDir 'captures'
	New-Item -ItemType Directory -Force $shots | Out-Null
	Copy-Item (Join-Path $Root "$qaDir/*.jpg") $shots -ErrorAction SilentlyContinue
	$count = @(Get-ChildItem $shots -Filter *.jpg).Count
	if ($qaClean -and -not $KeepCaptures) {
		git checkout -- $qaDir 2>$null
		git clean -fq -- $qaDir 2>$null # new shots that were never committed
	}
	if ($results[-1].Result -eq 'OK') { $results[-1].Note = "$count JPGs in $shots" }
}

Pop-Location
Write-Host "`nSummary"
$results | Format-Table Step, Result, Seconds, Note -AutoSize -Wrap | Out-String -Width 200 | Write-Host
Write-Host 'Logs:'
$results | Where-Object { $_.Log } | ForEach-Object { Write-Host ("  {0,-16} {1}" -f $_.Step, $_.Log) }
$failed = @($results | Where-Object { $_.Result -eq 'FAIL' })
if ($failed.Count -gt 0) {
	Write-Host "`nRELEASE GATE: FAIL ($($failed.Step -join ', '))" -ForegroundColor Red
	exit 1
}
Write-Host "`nRELEASE GATE: OK" -ForegroundColor Green
exit 0
