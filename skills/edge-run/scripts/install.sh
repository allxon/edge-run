#!/bin/sh
# Installs the edge-run CLI from an Edge Run release: picks the binary for
# this OS and architecture, checks it against the release's SHA256SUMS, and
# installs it as ~/.local/bin/edge-run (or $EDGE_RUN_INSTALL_DIR/edge-run).
# Linux and macOS; Windows has install.ps1, from Git Bash too.
#
# Where the releases are, by the line below: "gitlab" reads Allxon's GitLab
# package registry with the user's own `glab` sign-in (`glab auth login`), so
# this script never holds a token; "github:<owner>/<repo>" reads that public
# GitHub repository's Releases with no sign-in. The public copy of the skill
# is written with the second (packaging/github-skill.sh).
#
#   EDGE_RUN_VERSION      a release such as 1.2.3 (default: the latest)
#   EDGE_RUN_INSTALL_DIR  where to install (default: ~/.local/bin)
set -eu

releases="github:allxon/edge-run"

project="allxon.com%2Fdms-edge-run"
package="edge-run-cli"
# Named, so a glab whose default host is another GitLab still reads Allxon's.
host="gitlab.com"

fail() {
    echo "edge-run install: $*" >&2
    exit 1
}

case "$(uname -s)" in
    Linux) os=linux ;;
    Darwin) os=macos ;;
    MINGW* | MSYS* | CYGWIN*) fail "on Windows, run: powershell -ExecutionPolicy Bypass -File \"$(dirname "$0")/install.ps1\"" ;;
    *) fail "no edge-run build for $(uname -s); builds exist for Linux, macOS and Windows" ;;
esac
case "$(uname -m)" in
    x86_64 | amd64) arch=x86_64 ;;
    aarch64 | arm64) arch=aarch64 ;;
    *) fail "no edge-run build for $(uname -m); builds exist for x86_64 and aarch64" ;;
esac

# The tool each source reads with. For GitHub, get <url> prints the body and
# fails on an HTTP error, over HTTPS only, redirects included.
case "$releases" in
    gitlab)
        command -v glab >/dev/null 2>&1 ||
            fail "needs the GitLab CLI, glab (https://gitlab.com/gitlab-org/cli), signed in with 'glab auth login'"
        ;;
    github:*)
        repo="${releases#github:}"
        printf '%s\n' "$repo" | grep -Eq '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' ||
            fail "not a GitHub repository: $repo"
        # SHA256SUMS comes the same way as the binary, so only HTTPS keeps a
        # changed pair out: a wget that can't refuse plain HTTP (BusyBox's)
        # isn't used.
        if command -v curl >/dev/null 2>&1; then
            get() { curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' "$1"; }
        elif command -v wget >/dev/null 2>&1 && wget --help 2>&1 | grep -q -- '--https-only'; then
            get() { wget --https-only -q -O - "$1"; }
        else
            fail "needs curl (or GNU wget) to download"
        fi
        ;;
    *) fail "unknown release source: $releases" ;;
esac
if command -v sha256sum >/dev/null 2>&1; then
    sha256() { sha256sum "$1" | cut -d ' ' -f 1; }
elif command -v shasum >/dev/null 2>&1; then
    sha256() { shasum -a 256 "$1" | cut -d ' ' -f 1; }
else
    fail "needs sha256sum or shasum to check the download"
fi

version="${EDGE_RUN_VERSION:-}"
version="${version#v}"
if [ -z "$version" ]; then
    if [ "$releases" = gitlab ]; then
        latest=$(glab api --hostname "$host" "projects/$project/releases/permalink/latest") ||
            fail "couldn't read the latest release; is glab signed in to $host ('glab auth login --hostname $host') with access to allxon.com/dms-edge-run?"
    else
        latest=$(get "https://api.github.com/repos/$repo/releases/latest") ||
            fail "couldn't read the latest release of https://github.com/$repo"
    fi
    # The tag of the newest release, from the JSON without needing jq.
    version=$(printf '%s' "$latest" | tr ',' '\n' | sed -n 's/^.*"tag_name": *"v\{0,1\}\([^"]*\)".*$/\1/p' | head -n 1)
    [ -n "$version" ] || fail "the latest release names no version"
fi
# A release version only (1.2.3, or 1.2.3-rc.1): it goes into the API path.
if ! printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?$'; then
    fail "not a release version: $version"
fi

dir="${EDGE_RUN_INSTALL_DIR:-$HOME/.local/bin}"
# Without a trailing slash, so the PATH check below compares like with like.
while [ "${#dir}" -gt 1 ] && [ "${dir%/}" != "$dir" ]; do dir="${dir%/}"; done
mkdir -p "$dir"
work=$(mktemp -d "${TMPDIR:-/tmp}/edge-run-install.XXXXXX")
trap 'rm -rf "$work"' EXIT

download() {
    if [ "$releases" = gitlab ]; then
        glab api --hostname "$host" "projects/$project/packages/generic/$package/$version/$1" >"$work/$1"
    else
        get "https://github.com/$repo/releases/download/v$version/$1" >"$work/$1"
    fi || fail "couldn't download $1 of release $version"
}
download SHA256SUMS

# The binary's hash in SHA256SUMS, for one file name.
listed() { awk -v name="$1" '$2 == name || $2 == "*" name { print $1 }' "$work/SHA256SUMS"; }
# The binaries are edge-run-cli-<version>-<os>-<arch>; releases up to 0.2.1
# named them edge-run-<version>-<os>-<arch>, and stay installable.
file="edge-run-cli-$version-$os-$arch"
expected=$(listed "$file")
if [ -z "$expected" ]; then
    file="edge-run-$version-$os-$arch"
    expected=$(listed "$file")
fi
[ -n "$expected" ] || fail "release $version has no edge-run build for $os-$arch"
download "$file"
actual=$(sha256 "$work/$file")
[ "$actual" = "$expected" ] || fail "$file doesn't match the release's SHA256SUMS; not installed"

# Copied beside the target under a name of its own and checked there (a
# temporary directory may be mounted noexec), then renamed: a refused binary
# never replaces the installed edge-run, a running one is never half
# overwritten, and two installs at once don't mix.
new="$dir/.edge-run.new.$$"
trap 'rm -rf "$work"; rm -f "$new"' EXIT
cp "$work/$file" "$new" || fail "couldn't write to $dir"
chmod 0755 "$new"
said=$("$new" --version 2>/dev/null) || fail "the downloaded $file doesn't run; not installed"
[ "$said" = "edge-run $version" ] || fail "$file says '$said', expected 'edge-run $version'; not installed"
mv -f "$new" "$dir/edge-run" || fail "couldn't replace $dir/edge-run"
echo "installed $said as $dir/edge-run"
case ":$PATH:" in
    *":$dir:"*) ;;
    *) echo "note: $dir isn't on PATH; add it, or run $dir/edge-run" ;;
esac
