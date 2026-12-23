# Builds narrated tutorial videos from the frames and manifest.json written by tutorial_dm / tutorial_player.
# Usage: powershell -File build_tutorials.ps1 -Frames <folder with manifest.json> -Out <video.mp4> [-Voice "Microsoft Zira Desktop"]
# Needs ffmpeg/ffprobe on PATH. Narration uses the Windows speech voices (System.Speech).
param(
	[Parameter(Mandatory = $true)][string]$Frames,
	[Parameter(Mandatory = $true)][string]$Out,
	[string]$Voice = "Microsoft Zira Desktop",
	[int]$Rate = 0
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Speech

# Words the voice reads badly, spelled the way they should sound.
$say = @(
	@("dd2vtt", "D D 2 V T T"), @("uvtt", "U V T T"), @("Universal VTT", "Universal V T T"), @("UPnP", "U P N P"),
	@("Crypt_20x14", "Crypt 20 by 14"), @("DMG's", "D M G's"), @("DM's", "D M's"), @("DM ", "D M "), @("XP", "X P"),
	@("PNG, JPG and WEBP", "P N G, J P G and Web P"), @("Ctrl-click", "Control-click"), @("E key", "E key")
)
function Spoken([string]$t) {
	foreach ($p in $say) { $t = $t.Replace($p[0], $p[1]) }
	return $t
}

$manifest = Get-Content -Raw -Encoding UTF8 (Join-Path $Frames "manifest.json") | ConvertFrom-Json
$work = Join-Path $Frames "build"
New-Item -ItemType Directory -Force $work | Out-Null
$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
$synth.SelectVoice($Voice)
$synth.Rate = $Rate
$fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(44100, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)

$list = @()
$srt = @()
$t0 = 0.0
$n = $manifest.Count
for ($i = 0; $i -lt $n; $i++) {
	$s = $manifest[$i]
	$wav = Join-Path $work ("{0:D3}.wav" -f $i)
	$seg = Join-Path $work ("{0:D3}.mp4" -f $i)
	$synth.SetOutputToWaveFile($wav, $fmt)
	$synth.Speak((Spoken $s.say))
	$synth.SetOutputToNull()
	$len = [double](& ffprobe -v error -show_entries format=duration -of csv=p=0 $wav)
	$lead = 0.4
	$tail = if ($s.card) { 1.6 } else { 0.9 }
	$dur = [math]::Round($lead + $len + $tail + [double]$s.hold, 2)
	$vf = "scale=1920:1080:flags=lanczos,format=yuv420p"
	if ($i -eq 0) { $vf += ",fade=t=in:st=0:d=0.6" }
	if ($i -eq $n - 1) { $vf += (",fade=t=out:st={0}:d=0.8" -f ($dur - 0.8)) }
	$img = Join-Path $Frames $s.img
	$af = "adelay=400|400,apad"
	& ffmpeg -loglevel error -y -loop 1 -framerate 30 -i $img -i $wav -filter_complex "[0:v]$vf[v];[1:a]$af,aformat=sample_rates=44100:channel_layouts=stereo[a]" -map "[v]" -map "[a]" -t $dur -c:v libx264 -preset medium -crf 18 -tune stillimage -r 30 -c:a aac -b:a 160k $seg
	if ($LASTEXITCODE -ne 0) { throw "ffmpeg failed on step $i" }
	$list += "file '" + ($seg -replace "\\", "/") + "'"
	# Subtitles too, for players that show them (and for search).
	$a = [TimeSpan]::FromSeconds($t0 + $lead); $b = [TimeSpan]::FromSeconds($t0 + $lead + $len)
	$srt += ($i + 1); $srt += ("{0:hh\:mm\:ss\,fff} --> {1:hh\:mm\:ss\,fff}" -f $a, $b); $srt += $s.say; $srt += ""
	$t0 += $dur
	Write-Host ("step {0}/{1}  {2:N1}s  {3}" -f ($i + 1), $n, $dur, $s.title)
}
$synth.Dispose()
$lst = Join-Path $work "list.txt"
[IO.File]::WriteAllLines($lst, $list)
& ffmpeg -loglevel error -y -f concat -safe 0 -i $lst -c copy -movflags +faststart $Out
if ($LASTEXITCODE -ne 0) { throw "ffmpeg concat failed" }
[IO.File]::WriteAllLines([IO.Path]::ChangeExtension($Out, ".srt"), $srt, (New-Object System.Text.UTF8Encoding($false)))
Write-Host ("done: {0}  ({1:N0} s)" -f $Out, $t0)
