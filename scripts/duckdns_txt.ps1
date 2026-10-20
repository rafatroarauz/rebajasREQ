# Publica (create) o borra (delete) el TXT de DuckDNS para validar el certificado de Briefing por DNS-01. Lo llama
# win-acme (C:\win-acme-briefing) al emitir y en cada renovacion; no se ejecuta a mano. Ver guia_servidor.md, paso 5.2.
#
# Por que DNS-01: el puerto 80 del servidor solo responde desde America (filtro de red delante del servidor) y Let's
# Encrypt valida HTTP-01 desde varios paises. Por DNS, Let's Encrypt consulta a DuckDNS y no llega al servidor.
#
# DuckDNS guarda un solo TXT por dominio y lo responde para cualquier subdominio (_acme-challenge.briefing.<dominio>).
# Solo cambia el TXT: la IP (registro A) de REQ no se toca.
#
# El token de DuckDNS va en -ArchivoToken, solo en el servidor (nunca en git), legible solo por Administradores y SYSTEM.
#
# Argumentos que pasa win-acme: create|delete {Identifier} {RecordName} {Token}

param(
    [Parameter(Mandatory)][ValidateSet("create", "delete")][string]$Accion,
    [Parameter(Mandatory)][string]$Identificador,
    [string]$Registro,
    [string]$Valor,
    [string]$ArchivoToken = "C:\ProgramData\win-acme-briefing\duckdns_token.txt"
)
$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# briefing.pickupec.duckdns.org -> pickupec
$partes = $Identificador.ToLower().Split(".")
if ($partes.Count -lt 3 -or ($partes[-2..-1] -join ".") -ne "duckdns.org") { throw "No es un dominio de DuckDNS: ${Identificador}" }
$dominio = $partes[-3]
$token = (Get-Content $ArchivoToken -Raw).Trim()

$url = "https://www.duckdns.org/update?domains=${dominio}&token=${token}&verbose=true"
if ($Accion -eq "create") { $url += "&txt=" + [Uri]::EscapeDataString($Valor) } else { $url += "&txt=&clear=true" }

$respuesta = (Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 30).Content
# DuckDNS no manda charset: PowerShell 5.1 entrega el cuerpo como bytes
if ($respuesta -is [byte[]]) { $respuesta = [Text.Encoding]::UTF8.GetString($respuesta) }
if (-not $respuesta.StartsWith("OK")) { throw "DuckDNS respondio ${respuesta} (${Accion} ${dominio})" }
"DuckDNS ${Accion} TXT de ${dominio}: OK"
