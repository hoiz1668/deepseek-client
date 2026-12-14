# Сборка Android-релиза с Python-рантаймом.
#
# serious_python требует, чтобы приложение Python было упаковано до
# Gradle-сборки, а пути к app/site-packages передавались через переменные
# окружения. Этот скрипт делает оба шага согласованно.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$env:SERIOUS_PYTHON_VERSION = "3.14"
$env:SERIOUS_PYTHON_APP = Join-Path $root "build\serious_python_app"
$env:SERIOUS_PYTHON_SITE_PACKAGES = Join-Path $root "build\serious_python_site_packages"
New-Item -ItemType Directory -Force -Path $env:SERIOUS_PYTHON_APP | Out-Null
New-Item -ItemType Directory -Force -Path $env:SERIOUS_PYTHON_SITE_PACKAGES | Out-Null

dart run serious_python:main package python_app -p Android -r -r -r python_app/requirements.txt
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

flutter build apk --release --target-platform android-arm64
exit $LASTEXITCODE
