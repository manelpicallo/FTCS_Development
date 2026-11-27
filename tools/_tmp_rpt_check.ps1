$r = "$env:LOCALAPPDATA\Arma 3\Arma3_x64_2026-11-21_17-46-21.rpt"
$t = Get-Content $r
$stamp = "20:18:30"
$i = ($t | Select-String -SimpleMatch "token='SQD:DEFEND:1'" | Where-Object { $_.Line -match $stamp } | Select-Object -First 1).LineNumber
$t[$i..($i+40)] | Where-Object { $_ -notmatch "TGT-MARKER|MENU" } | Select-Object -First 15
