# Rebuilds this site from a commit of Glaive's universal branch: the demo build
# (ui/vite.demo.config.ts) of that commit, copied in with index.html as its page.
#
#   .\update.ps1                      # the tip of the universal branch
#   .\update.ps1 -Commit ed239d9      # a given commit
#   .\update.ps1 -Source D:\glaive    # another checkout (default: ..\GLAIVE-universal)
#
# It builds from the commit, never from the checkout's working tree, so work
# in progress there never reaches the site. Commit the result yourself.

param(
  [string]$Commit = 'universal',
  [string]$Source = (Join-Path $PSScriptRoot '..\GLAIVE-universal')
)
$ErrorActionPreference = 'Stop'
$site = $PSScriptRoot
$sha = (git -C $Source rev-parse --short $Commit).Trim()
if (-not $sha) { throw "No commit $Commit in $Source" }

$work = Join-Path ([IO.Path]::GetTempPath()) "glaive-pages-$sha"
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Force $work | Out-Null

# Every file under ui/ at that commit. Not `git archive`: the repo marks the
# demo export-ignore, so the shippable zip leaves it out, and that would too.
Write-Host "Exporting ui/ at $sha ..."
$files = git -C $Source ls-tree -r --name-only $sha ui
foreach ($f in $files) {
  $dest = Join-Path $work ($f -replace '/', '\')
  New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
  # cmd's redirect keeps the bytes as they are (PowerShell's would re-encode the mp3s).
  cmd /c "git -C `"$Source`" show `"${sha}:$f`" > `"$dest`""
  if ($LASTEXITCODE) { throw "Could not export $f" }
}

# The packages: the checkout's own, else installed here.
$ui = Join-Path $work 'ui'
$mods = Join-Path $Source 'ui\node_modules'
if (Test-Path $mods) { New-Item -ItemType Junction -Path (Join-Path $ui 'node_modules') -Target $mods | Out-Null }
else { cmd /c "npm --prefix `"$ui`" ci 2>&1"; if ($LASTEXITCODE) { throw 'npm ci failed' } }

Write-Host 'Building the demo ...'
Push-Location $ui
# Through cmd: Vite warns on stderr, which Windows PowerShell would take for a failure.
try { cmd /c 'npx vite build -c vite.demo.config.ts 2>&1'; if ($LASTEXITCODE) { throw 'Build failed' } }
finally { Pop-Location }
$dist = Join-Path $ui 'dist-demo'

# Out with the old build, in with the new. README, this script and git stay.
foreach ($old in 'index.html', 'assets', 'glaive.svg', 'glaive.webp') {
  $p = Join-Path $site $old
  if (Test-Path $p) { Remove-Item -Recurse -Force $p }
}
Copy-Item -Recurse (Join-Path $dist 'assets') $site
Get-ChildItem $dist -File | Where-Object Name -ne 'demo.html' | Copy-Item -Destination $site

# The page: a title, a description and an icon for the tab and for link previews.
$html = [IO.File]::ReadAllText((Join-Path $dist 'demo.html'))
$head = @'
    <meta name="description" content="Glaive runs several Claude Code workspaces at once, one per coding task, and tracks their pull requests. An interactive demo on sample data." />
    <meta property="og:title" content="Glaive: an interactive demo" />
    <meta property="og:description" content="Several Claude Code workspaces at once, one per coding task, with their pull requests. Sample data: click anything." />
    <meta property="og:image" content="glaive.webp" />
    <link rel="icon" href="glaive.svg" type="image/svg+xml" />
'@
$html = $html -replace '<title>[^<]*</title>', "<title>Glaive: an interactive demo</title>`n$head"
[IO.File]::WriteAllText((Join-Path $site 'index.html'), $html, (New-Object Text.UTF8Encoding $false))
Set-Content -Path (Join-Path $site 'BUILT_FROM') -Value $sha -Encoding ascii

Remove-Item -Recurse -Force $work
Write-Host "Done: the site is the demo of $sha. Check it with 'npx serve .' and commit."
