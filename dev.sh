#!/usr/bin/env bash
# Everything needed to change Autopilot and test it. Works on Linux, Mac, and Windows in Git Bash.
set -euo pipefail
cd "$(dirname "$0")"

TOOLS=.tools
URL=${ATLAS_TOOLS_URL:-https://raw.githubusercontent.com/Pepperman0/atlasbss-autopilot/tools/files}
SUMS=.vscode/tools.sha256
export PATH="$PWD/$TOOLS:$PATH"

usage() {
	cat <<'TEXT'
./dev.sh setup          Downloads the tools, only needed once
./dev.sh build          Builds dist/script.luau, the one to try in the game
./dev.sh check          Checks the formatting and types
./dev.sh test [name]    Runs every test, or one: startup, menu, fixes, plan, rates, quests, targets
./dev.sh format         Fixes the formatting
./dev.sh all            Builds, checks and tests. Run this before a pull request.
./dev.sh release 0.30.0 Builds release/autopilot.luau as that version and tests it (only for the maintainer)
TEXT
}

fail() {
	echo "$*" >&2
	exit 1
}

sha256() {
	if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

download() {
	local file=$1 to=$2 wanted
	wanted=$(awk -v f="$file" '$2 == f { print $1 }' "$SUMS")
	[ -n "$wanted" ] || fail "$file isn't in $SUMS"
	curl -fsSL --retry 3 -o "$to" "$URL/$file" || fail "Couldn't download $file"
	[ "$(sha256 "$to")" = "$wanted" ] || { rm -f "$to"; fail "$file isn't the file it should be, so it was deleted. Get the newest version of the branch and try again."; }
}

extract() {
	if command -v unzip >/dev/null; then
		unzip -qo "$1" -d "$TOOLS"
	elif [ -x /c/Windows/System32/tar.exe ]; then
		/c/Windows/System32/tar.exe -xf "$1" -C "$TOOLS"
	else
		fail "Install unzip first"
	fi
}

setup() {
	local os cpu file
	case "$(uname -s)" in
		Linux) os=linux ;;
		Darwin) os=macos ;;
		MINGW* | MSYS* | CYGWIN*) os=windows ;;
		*) fail "There are no tools for $(uname -s)" ;;
	esac
	case "$(uname -m)" in
		x86_64 | amd64) cpu=x64 ;;
		arm64 | aarch64) cpu=arm64 ;;
		*) fail "There are no tools for $(uname -m)" ;;
	esac
	#not every tool has a build for arm, Windows runs the other one too
	[ "$os" = windows ] && cpu=x64

	rm -rf "$TOOLS"
	mkdir -p "$TOOLS"
	for tool in lune darklua stylua luau-lsp; do
		file="$tool-$os-$cpu.zip"
		[ "$tool-$os" = luau-lsp-macos ] && file=luau-lsp-macos.zip
		echo "Getting $file"
		download "$file" "$TOOLS/$file"
		extract "$TOOLS/$file"
		rm "$TOOLS/$file"
	done
	download roblox.d.luau "$TOOLS/roblox.d.luau"
	chmod +x "$TOOLS"/*
	sha256 "$SUMS" >"$TOOLS/version"
	echo "Ready. Try ./dev.sh all"
}

#also runs again when a tool was updated
need_tools() {
	[ "$(cat "$TOOLS/version" 2>/dev/null)" = "$(sha256 "$SUMS")" ] || setup
}

build() {
	lune run .vscode/build.luau >"$TOOLS/build.txt" 2>&1 || { cat "$TOOLS/build.txt"; fail "The build failed"; }
	echo "Built dist/script.luau"
}

check() {
	local ok=0
	stylua --check src/ || { echo "Run ./dev.sh format to fix the formatting"; ok=1; }
	luau-lsp analyze --settings=.vscode/settings.json --sourcemap=bss/sourcemap.json \
		--definitions:@roblox="$TOOLS/roblox.d.luau" src/ >"$TOOLS/types.txt" 2>&1 || { cat "$TOOLS/types.txt"; ok=1; }
	[ "$ok" = 0 ] || fail "The check failed"
	echo "Formatting and types are fine"
}

run_tests() {
	local tests=("$@") pids=() failed=0 i
	[ ${#tests[@]} -gt 0 ] || tests=(startup menu fixes plan rates quests targets)
	for i in "${!tests[@]}"; do
		[ -f "tests/${tests[$i]}.luau" ] || fail "There is no test called ${tests[$i]}"
		lune run "tests/${tests[$i]}.luau" >"$TOOLS/test_$i.txt" 2>&1 &
		pids+=($!)
	done
	for i in "${!tests[@]}"; do
		if wait "${pids[$i]}"; then
			echo "ok   ${tests[$i]}"
		else
			echo "FAIL ${tests[$i]}"
			grep -v '^ok' "$TOOLS/test_$i.txt" || true
			failed=1
		fi
	done
	[ "$failed" = 0 ] || fail "A test failed"
}

release() {
	local version=${1#v} last
	[[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || fail "Which version? For example: ./dev.sh release 0.30.0"
	last=$(grep -oE 'Atlas Autopilot v[0-9]+\.[0-9]+\.[0-9]+' release/autopilot.luau | head -1 | sed 's/.* v//' || true)
	if [ -n "$last" ]; then
		awk -v a="$last" -v b="$version" 'BEGIN { split(a, x, "."); split(b, y, "."); for (i = 1; i <= 3; i++) if (x[i] + 0 != y[i] + 0) exit !(y[i] + 0 > x[i] + 0); exit 1 }' ||
			fail "v$version isn't newer than v$last"
	fi
	grep -qxF "## v$version" CHANGELOG.md || fail "Write what changed under \"## v$version\" in CHANGELOG.md first"
	git diff --quiet HEAD -- src/build_title.luau || fail "src/build_title.luau was changed, commit or undo that first"
	trap 'git checkout -q -- src/build_title.luau' EXIT
	printf 'return "Atlas Autopilot v%s"\n' "$version" >src/build_title.luau
	build
	check
	run_tests
	cp dist/script.luau release/autopilot.luau
	echo "release/autopilot.luau is v$version. To release it:"
	echo "  git commit -am \"Release v$version\" && git tag v$version && git push origin HEAD:autopilot v$version"
}

command=${1:-help}
[ $# -eq 0 ] || shift
case "$command" in
	setup | build | check | format | test | all | release) ;;
	*) usage; exit 0 ;;
esac

[ "$command" = setup ] || need_tools
case "$command" in
	setup) setup ;;
	build) build ;;
	#the types need files that the build makes
	check) build; check ;;
	format) stylua src/ tests/ ;;
	test) build; run_tests "$@" ;;
	all) build; check; run_tests ;;
	release) release "${1:-}" ;;
esac
