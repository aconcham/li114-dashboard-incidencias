<#
Actualiza el dashboard web de incidencias ACC (LI-114) con la última exportación de Excel. UN SOLO CLIC.

Uso: doble clic en ACTUALIZAR_DASHBOARD.bat.
  - Toma el 'Resumen de incidencias-AAAAMMDDhhmm.xlsx' más reciente de la carpeta Descargas.
    (También se puede arrastrar el Excel encima del .bat.)
  - La primera vez instala Git, Python, pandas y openpyxl, y descarga el repositorio.
  - La primera vez que publica, se abre el navegador para iniciar sesión en GitHub (una sola vez).

Opciones: -Archivo "ruta.xlsx"   usar un Excel concreto
          -SinPublicar           generar los datos sin subirlos (para probar)
#>
param(
    [string]$Archivo,
    [switch]$SinPublicar
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$env:PYTHONIOENCODING = "utf-8"

$REPO_URL = "https://github.com/aconcham/li114-dashboard-incidencias.git"
$WEB      = "https://aconcham.github.io/li114-dashboard-incidencias/#resumen"
$DESCARGAS = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
if (-not $DESCARGAS) { $DESCARGAS = Join-Path $env:USERPROFILE "Downloads" }

function Paso($t)  { Write-Host "`n== $t" -ForegroundColor Cyan }
function Ok($t)    { Write-Host "   $t" -ForegroundColor Green }
function Falla($t) { Write-Host "`nERROR: $t" -ForegroundColor Red; Write-Host "Toma una foto de esta ventana y envíasela a Ayrton."; exit 1 }

# Tras instalar algo, la ventana actual no ve el PATH nuevo: se recarga y se agregan las rutas típicas.
function Recargar-Path {
    $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
                [Environment]::GetEnvironmentVariable("Path", "User") + ";" +
                "$env:ProgramFiles\Git\cmd;$env:LOCALAPPDATA\Programs\Git\cmd;" +
                "$env:LOCALAPPDATA\Programs\Python\Launcher;$env:LOCALAPPDATA\Programs\Python\Python312"
}

function Instalar($id, $nombre) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Falla "Falta $nombre y este Windows no tiene 'winget' para instalarlo solo."
    }
    Ok "Instalando $nombre (solo la primera vez, puede tardar unos minutos; si Windows pregunta, acepta)..."
    winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
    Recargar-Path
}

function Buscar-Python {
    # 'python' puede ser el atajo de la Microsoft Store, que no sirve: se prueba que de verdad ejecute.
    foreach ($cand in @(@("py", "-3"), @("python"))) {
        if (Get-Command $cand[0] -ErrorAction SilentlyContinue) {
            $resto = @($cand | Select-Object -Skip 1)
            $v = & $cand[0] @resto -c "import sys; print(sys.version_info >= (3, 9))" 2>$null
            if ($LASTEXITCODE -eq 0 -and $v -eq "True") { return ,$cand }
        }
    }
    return $null
}

# --- 1. Herramientas (se instalan solas) ------------------------------------
Paso "Revisando programas necesarios"
Recargar-Path
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Instalar "Git.Git" "Git" }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Falla "No se pudo instalar Git. Cierra esta ventana y vuelve a hacer doble clic; si sigue, reinicia la PC." }

$PY = Buscar-Python
if (-not $PY) { Instalar "Python.Python.3.12" "Python"; $PY = Buscar-Python }
if (-not $PY) { Falla "No se pudo instalar Python. Cierra esta ventana y vuelve a hacer doble clic; si sigue, reinicia la PC." }
$PYEXE = $PY[0]; $PYARGS = @($PY | Select-Object -Skip 1)

& $PYEXE @PYARGS -c "import pandas, openpyxl" 2>$null
if ($LASTEXITCODE -ne 0) {
    Ok "Instalando pandas y openpyxl (solo la primera vez)..."
    & $PYEXE @PYARGS -m pip install --user --quiet --disable-pip-version-check pandas openpyxl 2>$null
    & $PYEXE @PYARGS -c "import pandas, openpyxl" 2>$null
    if ($LASTEXITCODE -ne 0) { Falla "No se pudo instalar pandas/openpyxl (¿hay internet?)." }
}
Ok "Git y Python listos."

# --- 2. Repositorio ---------------------------------------------------------
Paso "Preparando el repositorio"
# Si este script está dentro del repo (carpeta actualizar\), se usa ese; si no, se descarga en source\repos.
$padre = Split-Path $PSScriptRoot -Parent
if (Test-Path (Join-Path $padre "build_data.py")) {
    $REPO = $padre
} else {
    $REPO = Join-Path $env:USERPROFILE "source\repos\li114-dashboard-incidencias"
    if (-not (Test-Path (Join-Path $REPO "build_data.py"))) {
        Ok "Descargando el dashboard (solo la primera vez)..."
        New-Item -ItemType Directory -Force (Split-Path $REPO -Parent) | Out-Null
        git clone --quiet $REPO_URL $REPO
        if ($LASTEXITCODE -ne 0) { Falla "No se pudo descargar $REPO_URL (¿hay internet?)." }
    }
}
Set-Location $REPO

# Firma de los cambios: se pone sola con el usuario de Windows.
if (-not (git config user.email)) {
    git config user.name  "$env:USERNAME (LI-114)"
    git config user.email "$($env:USERNAME.ToLower() -replace '[^a-z0-9._-]', '')@li114.local"
}

git fetch --quiet origin
if ($LASTEXITCODE -ne 0) { Falla "No se pudo conectar con GitHub (¿hay internet?)." }
$RAMA = (git rev-parse --abbrev-ref HEAD)
if ($REPO -eq $padre) {
    # Repo de trabajo (de Ayrton): no se toca nada local, solo se avanza si es seguro.
    if (git status --porcelain -- docs) { Falla "Hay cambios sin publicar en $REPO\docs." }
    git merge --ff-only --quiet "origin/$RAMA"
    if ($LASTEXITCODE -ne 0) { Falla "No se pudo actualizar el repositorio (git pull)." }
} else {
    # Clon dedicado: se deja exactamente como está en GitHub (descarta cualquier cosa a medias).
    git reset --quiet --hard "origin/$RAMA"
}
Ok "Repositorio al día."

# --- 3. Excel ---------------------------------------------------------------
Paso "Buscando la exportación de ACC"
if (-not $Archivo) {
    $ultimo = Get-ChildItem $DESCARGAS -Filter "Resumen de incidencias*.xlsx" -ErrorAction SilentlyContinue |
              Where-Object { $_.Name -match '\d{12}' -and $_.Name -notlike '~$*' } |
              Sort-Object { [regex]::Match($_.Name, '\d{12}').Value } | Select-Object -Last 1
    if ($ultimo) {
        $Archivo = $ultimo.FullName
    } else {
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = "Elige la exportación 'Resumen de incidencias' de ACC"
        $dlg.Filter = "Resumen de incidencias (*.xlsx)|Resumen de incidencias*.xlsx|Excel (*.xlsx)|*.xlsx"
        $dlg.InitialDirectory = $DESCARGAS
        if ($dlg.ShowDialog() -ne "OK") { Falla "No se encontró el Excel en Descargas y no se eligió ninguno." }
        $Archivo = $dlg.FileName
    }
}
if (-not (Test-Path $Archivo)) { Falla "No existe el archivo: $Archivo" }
$Archivo = (Resolve-Path $Archivo).Path
$nombre = Split-Path $Archivo -Leaf
if ($nombre -notmatch '^Resumen de incidencias.*\d{12}.*\.xlsx$') {
    Falla "El Excel debe conservar el nombre que le pone ACC (p. ej. 'Resumen de incidencias-202612201616.xlsx'). No lo renombres."
}
Ok $nombre

$actual = (Get-Content docs\data\incidencias.json -Raw -Encoding UTF8 | ConvertFrom-Json).meta
if ($actual.archivo -eq $nombre) {
    Write-Host "`nEste corte ya estaba publicado. No hay nada que hacer." -ForegroundColor Yellow
    Write-Host "(Si querías subir uno nuevo, descárgalo de ACC a Descargas y vuelve a hacer doble clic.)"
    exit 0
}
$sello = [regex]::Match($nombre, '\d{12}').Value
$nuevoCorte = [datetime]::ParseExact($sello, "yyyyMMddHHmm", $null).AddHours(-5)
if ($nuevoCorte -lt [datetime]$actual.corte) {
    Falla "Este Excel ($($nuevoCorte.ToString('yyyy-MM-dd HH:mm'))) es más antiguo que el que ya está publicado ($($actual.corte)). Descarga uno nuevo de ACC."
}

# --- 4. Generar datos -------------------------------------------------------
Paso "Generando los datos del dashboard"
& $PYEXE @PYARGS build_data.py --archivo $Archivo
if ($LASTEXITCODE -ne 0) { git checkout -- docs/data; Falla "No se pudieron generar los datos (mira el mensaje de arriba). No se publicó nada." }

if ($SinPublicar) {
    Write-Host "`nModo prueba: datos generados en $REPO\docs\data, sin publicar." -ForegroundColor Yellow
    exit 0
}

# --- 5. Publicar ------------------------------------------------------------
Paso "Publicando en la web"
Write-Host "   (La primera vez se abre el navegador para iniciar sesión en GitHub: hazlo y vuelve a esta ventana.)"
$fecha = $nuevoCorte.ToString("yyyy-MM-dd")
git add docs/data
git commit --quiet -m "Corte ACC $fecha"
git push --quiet origin HEAD
if ($LASTEXITCODE -ne 0) {
    git reset --quiet --hard "origin/$RAMA"
    Falla "No se pudo subir a GitHub. ¿Iniciaste sesión con la cuenta que Ayrton autorizó? No se publicó nada."
}

Write-Host "`nLISTO: corte $fecha publicado." -ForegroundColor Green
Write-Host "La web se actualiza en 1-2 minutos: $WEB"
Start-Process $WEB
