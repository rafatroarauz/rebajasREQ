# Borra los logs de Briefing que NSSM ya rotó (briefing-<fecha>.log) con más de -Dias días. El log activo
# (briefing.log) no se toca. NSSM rota a los 10 MB pero no borra los viejos: este script se programa a diario.
#
# Uso (lo programa un administrador; ver guia_servidor.md, paso 4.6):
#   powershell -ExecutionPolicy Bypass -File C:\apps\briefingREQ\scripts\limpiar_logs.ps1 -Dias 30

param(
    [string]$Carpeta = "C:\apps\briefingREQ",
    [int]$Dias = 30
)
$ErrorActionPreference = "Stop"

$limite = (Get-Date).AddDays(-$Dias)
Get-ChildItem (Join-Path $Carpeta "logs") -Filter "briefing-*.log" |
    Where-Object { $_.LastWriteTime -lt $limite } |
    Remove-Item -Force
