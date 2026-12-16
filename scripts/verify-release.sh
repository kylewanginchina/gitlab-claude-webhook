#!/usr/bin/env bash
# Exercise the release script without contacting a registry or GitHub.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir -p "$root"/{scripts,bin,frontend}
cp scripts/{publish-release.sh,release-version.cjs} "$root/scripts/"
cp package*.json "$root/"
cp frontend/package*.json "$root/frontend/"
cd "$root"
git init -q
git add scripts
git -c user.name=Fixture -c user.email=test@example.org commit -qm fixture
tag=$(node scripts/release-version.cjs)
git tag "$tag"
export GITHUB_REF_NAME="$tag" GITHUB_REPOSITORY=Example/Project GH_TOKEN=offline GITHUB_ACTOR=test
export PATH="$root/bin:$PATH" CALLS="$root/calls"

cat > bin/docker <<'MOCK'
#!/usr/bin/env bash
set -eu
echo "$*" >> "$CALLS"
case $1 in
  inspect) git rev-parse HEAD ;;
  save) echo "$2" ;;
  push) if [[ $2 == *":${FAIL_PUSH:-none}" ]]; then exit 1; fi ;;
  buildx) printf 'Digest: sha256:%064d\n' 1 ;;
  login) cat >/dev/null ;;
  tag|logout) ;;
  *) exit 1 ;;
esac
MOCK
cat > bin/gh <<'MOCK'
#!/usr/bin/env bash
set -eu
echo "$*" >> "$CALLS"
if [[ $2 == list ]]; then echo "${PUBLISHED:-}"; exit; fi
[[ $2 == create && $3 == "$GITHUB_REF_NAME" ]]
cd "$(dirname "${!#}")"
sha256sum -c SHA256SUMS
grep -q "ghcr.io/example/project:$3-toolchain" notes.md
MOCK
chmod +x bin/gh bin/docker

bash scripts/publish-release.sh
grep -q "^release create $tag " "$CALLS"
for suffix in "$tag" "$tag-toolchain" latest latest-toolchain; do
  grep -Fxq "push ghcr.io/example/project:$suffix" "$CALLS"
done

for fault in "FAIL_PUSH=$tag-toolchain" "GITHUB_REF_NAME=$tag-rc.1" "PUBLISHED=$tag" "PUBLISHED=v999999.0.0"; do
  : > "$CALLS"
  if env "$fault" bash scripts/publish-release.sh >/dev/null 2>&1; then
    echo "Unexpected success for $fault" >&2
    exit 1
  fi
  if grep -Eq 'release create|push .*:latest' "$CALLS"; then
    echo "Unexpected release or rolling tag update for $fault" >&2
    exit 1
  fi
done
