# Installs the edge-run CLI on Windows from an Edge Run release: checks the
# download against the release's SHA256SUMS and that Allxon signed it, and
# installs it as %LOCALAPPDATA%\Programs\edge-run\edge-run.exe (or in
# EDGE_RUN_INSTALL_DIR), and adds that directory to the user's own PATH. Run
# again, it upgrades. From any shell:
#
#   powershell -ExecutionPolicy Bypass -File install.ps1
#
# Where the releases are, by the line below: 'gitlab' reads Allxon's GitLab
# package registry with the user's own glab sign-in (glab auth login), so this
# script never holds a token; 'github:<owner>/<repo>' reads that public GitHub
# repository's Releases with no sign-in. The public copy of the skill is
# written with the second (packaging/github-skill.sh).
#
#   EDGE_RUN_VERSION      a release such as 1.2.3 (default: the latest)
#   EDGE_RUN_INSTALL_DIR  where to install
#
# ASCII only: Windows PowerShell 5.1 reads a script in the system's code page.
$ErrorActionPreference = 'Stop'

$releases = 'github:allxon/edge-run'

$publisher = 'Allxon Inc.'
$project = 'allxon.com%2Fdms-edge-run'
$package = 'edge-run-cli'
# Named, so a glab whose default host is another GitLab still reads Allxon's.
$gitlabHost = 'gitlab.com'

function Fail($message) {
    [Console]::Error.WriteLine("edge-run install: $message")
    exit 1
}

# Started under PowerShell 7, Windows PowerShell can be given 7's modules,
# which it can't load.
if ($PSVersionTable.PSVersion.Major -le 5) {
    $env:PSModulePath = "$PSHOME\Modules"
}

if (-not [Environment]::Is64BitOperatingSystem) {
    Fail 'no edge-run build for 32-bit Windows'
}

function Find-Program($name) {
    $found = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { $found.Source }
}

$repo = $null
if ($releases -eq 'gitlab') {
    $glab = Find-Program 'glab'
    if (-not $glab) {
        Fail "needs the GitLab CLI, glab (https://gitlab.com/gitlab-org/cli), signed in with 'glab auth login'"
    }
} elseif ($releases -match '^github:([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)$') {
    $repo = $Matches[1]
    $curl = Find-Program 'curl.exe'
    if (-not $curl) { Fail 'needs curl.exe, which is part of Windows 11' }
} else {
    Fail "unknown release source: $releases"
}

# Runs a program with its output in a file, byte for byte: PowerShell's own
# > would turn a binary into text. True if it succeeded.
function Save-Output($program, $arguments, $path) {
    $process = Start-Process -FilePath $program -ArgumentList $arguments -RedirectStandardOutput $path -NoNewWindow -Wait -PassThru
    $process.ExitCode -eq 0
}

function Get-FromGitLab($apiPath, $path) {
    Save-Output $glab @('api', '--hostname', $gitlabHost, $apiPath) $path
}

# HTTPS only, redirects included.
function Get-FromGitHub($url, $path) {
    Save-Output $curl @('--fail', '--silent', '--show-error', '--location', '--proto', '=https', '--proto-redir', '=https', $url) $path
}

$work = Join-Path ([IO.Path]::GetTempPath()) "edge-run-install.$([Guid]::NewGuid().ToString('N'))"
$new = $null
[void](New-Item -ItemType Directory -Path $work)
try {
    $version = "$env:EDGE_RUN_VERSION" -replace '^v', ''
    if (-not $version) {
        $latest = Join-Path $work 'latest.json'
        if ($repo) {
            if (-not (Get-FromGitHub "https://api.github.com/repos/$repo/releases/latest" $latest)) {
                Fail "couldn't read the latest release of https://github.com/$repo"
            }
        } elseif (-not (Get-FromGitLab "projects/$project/releases/permalink/latest" $latest)) {
            Fail "couldn't read the latest release; is glab signed in to $gitlabHost ('glab auth login --hostname $gitlabHost') with access to allxon.com/dms-edge-run?"
        }
        $version = "$((Get-Content -Raw -LiteralPath $latest | ConvertFrom-Json).tag_name)" -replace '^v', ''
        if (-not $version) { Fail 'the latest release names no version' }
    }
    # A release version only (1.2.3, or 1.2.3-rc.1): it goes into the API path.
    if ($version -notmatch '\A[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?\z') {
        Fail "not a release version: $version"
    }

    function Get-ReleaseFile($name) {
        $path = Join-Path $work $name
        if ($repo) {
            $ok = Get-FromGitHub "https://github.com/$repo/releases/download/v$version/$name" $path
        } else {
            $ok = Get-FromGitLab "projects/$project/packages/generic/$package/$version/$name" $path
        }
        if (-not $ok) { Fail "couldn't download $name of release $version" }
        $path
    }

    # Windows on Arm runs this build too, under its own emulation.
    $file = "edge-run-cli-$version-windows-x86_64.exe"
    $expected = $null
    foreach ($line in Get-Content -LiteralPath (Get-ReleaseFile 'SHA256SUMS')) {
        $hash, $name = $line -split '\s+\*?', 2
        if ($name -eq $file) { $expected = $hash }
    }
    if (-not $expected) { Fail "release $version has no edge-run build for Windows" }
    $download = Get-ReleaseFile $file
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $download).Hash -ne $expected) {
        Fail "$file doesn't match the release's SHA256SUMS; not installed"
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $download
    if ($signature.Status -ne 'Valid') {
        Fail "$file has no valid signature ($($signature.Status)); not installed"
    }
    $signer = $signature.SignerCertificate.GetNameInfo('SimpleName', $false)
    if ($signer -ne $publisher) {
        Fail "$file is signed by '$signer', not '$publisher'; not installed"
    }

    $dir = $env:EDGE_RUN_INSTALL_DIR
    if (-not $dir) { $dir = Join-Path $env:LOCALAPPDATA 'Programs\edge-run' }
    # .NET's calls below don't follow PowerShell's current directory.
    $dir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($dir).TrimEnd('\')
    [void](New-Item -ItemType Directory -Force -Path $dir)

    # Checked beside the target under a name of its own, so a refused binary
    # never replaces the installed one.
    $new = Join-Path $dir "edge-run.new.$PID.exe"
    Copy-Item -LiteralPath $download -Destination $new
    try { $said = "$(& $new --version)" } catch { Fail "the downloaded $file doesn't run; not installed" }
    if ($said -ne "edge-run $version") {
        Fail "$file says '$said', expected 'edge-run $version'; not installed"
    }

    $target = Join-Path $dir 'edge-run.exe'
    $old = "$target.$PID.old"
    if (Test-Path -LiteralPath $target) {
        # Windows locks a running program. The daemon exits once it has no
        # request left, so a command being followed isn't cut off.
        try { [void](& $target daemon stop) } catch { }
        $deadline = (Get-Date).AddSeconds(5)
        while ($true) {
            try {
                [IO.File]::Open($target, 'Open', 'ReadWrite', 'None').Dispose()
                break
            } catch {
                if ((Get-Date) -ge $deadline) { break }
                Start-Sleep -Milliseconds 200
            }
        }
        # A running program can still be renamed. The next daemon to start
        # removes the file if it can't be removed now.
        [IO.File]::Move($target, $old)
    }
    try {
        [IO.File]::Move($new, $target)
    } catch {
        if (Test-Path -LiteralPath $old) { [IO.File]::Move($old, $target) }
        Fail "couldn't write ${target}: $_"
    }
    if (Test-Path -LiteralPath $old) {
        try { [IO.File]::Delete($old) } catch { }
    }
    Write-Output "installed $said as $target"

    function Test-Listed($path) {
        ("$path" -split ';' | ForEach-Object { $_.TrimEnd('\') }) -contains $dir
    }
    # What new terminals get. This process's own PATH can differ from it.
    $saved = "$([Environment]::GetEnvironmentVariable('Path', 'Machine'));$([Environment]::GetEnvironmentVariable('Path', 'User'))"
    $onPath = Test-Listed $saved
    if (-not $onPath) {
        try {
            # Through the registry: .NET's own call would write every entry
            # such as %USERPROFILE%\bin back with its current value.
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
            try {
                $kind = 'ExpandString'
                if ($key.GetValueNames() -contains 'Path') { $kind = $key.GetValueKind('Path') }
                $entries = "$($key.GetValue('Path', '', 'DoNotExpandEnvironmentNames'))".TrimEnd(';')
                $key.SetValue('Path', "$entries;$dir".TrimStart(';'), $kind)
            } finally { $key.Dispose() }
            $onPath = $true
            Write-Output "added $dir to your PATH"
            # Removes a variable that doesn't exist: with it .NET tells the
            # running programs that the environment changed, so terminals
            # opened from now on get the new PATH.
            [Environment]::SetEnvironmentVariable('EDGE_RUN_PATH_CHANGED', $null, 'User')
        } catch { }
    }
    if (-not $onPath) {
        Write-Output "note: $dir isn't on PATH; run $target, or add the directory in Settings > System > About > Advanced system settings > Environment Variables"
    } elseif (-not (Test-Listed $env:PATH)) {
        Write-Output "note: open a new terminal to use edge-run by its name; until then run $target"
    }
} finally {
    if ($new) { Remove-Item -LiteralPath $new -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
exit 0
