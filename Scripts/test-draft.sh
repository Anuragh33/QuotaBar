#!/bin/bash
# Rehearse the draft command with disposable assets and a local gh stub.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sed -n '/^          \[\[ "\$MANIFEST"/,$p' .github/workflows/release.yml > "$work/draft"
cd "$work"
for name in QuotaBar.dmg release-notes.md appcast.xml; do echo "test $name" > "$name"; done
shasum -a 256 QuotaBar.dmg > QuotaBar.dmg.sha256
shasum -a 256 QuotaBar.dmg QuotaBar.dmg.sha256 appcast.xml release-notes.md > transfer.sha256
export MANIFEST="$(shasum -a 256 transfer.sha256 |cut -d ' ' -f1)"
export GITHUB_REPOSITORY=example/local
export SIGNED_COMMIT=0123456789012345678901234567890123456789
cat > gh <<'STUB'
#!/bin/bash
if [[ "$1" == api ]]; then
  [[ "$2" == "repos/$GITHUB_REPOSITORY/commits/$GITHUB_REF_NAME" && "$3" == --jq && "$4" == .sha ]] || exit 1
  echo "${TEST_COMMIT:-$SIGNED_COMMIT}"
else
  echo "$@" > args
fi
STUB
chmod +x gh
if ! command -v sha256sum >/dev/null; then
  printf '%s\n' '#!/bin/bash' 'exec shasum -a 256 "$@"' > sha256sum
  chmod +x sha256sum
fi
export PATH="$PWD:$PATH"
unset GH_TOKEN GITHUB_TOKEN
GITHUB_REF_NAME=v1.0.0 bash -e draft
grep -- '--draft' args
if grep -q -- '--prerelease' args; then exit 1; fi
export GITHUB_REF_NAME=v1.0.0-rc.4
bash -e draft
grep -- '--draft --prerelease --latest=false' args
rm args
if TEST_COMMIT=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa bash -e draft >check.log 2>&1 || test -f args; then exit 1; fi
grep -q 'no longer points' check.log
if GITHUB_REF_NAME=v1.0.0-rc.0 bash -e draft >check.log 2>&1 || test -f args; then exit 1; fi
echo 'Moved and malformed tags rejected'
echo modified >> release-notes.md
if bash -e draft >check.log 2>&1 || test -f args; then exit 1; fi
shasum -a 256 QuotaBar.dmg QuotaBar.dmg.sha256 appcast.xml release-notes.md > transfer.sha256
if bash -e draft >check.log 2>&1 || test -f args; then exit 1; fi
echo 'Both tampering cases rejected'
