#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

tag=$(node scripts/release-version.cjs "${GITHUB_REF_NAME:?}")
image="ghcr.io/${GITHUB_REPOSITORY,,}"
revision=$(git rev-parse HEAD)
[[ $(git rev-parse "refs/tags/$tag^{commit}") == "$revision" ]]
# Reject an old tag or a replay before changing either rolling tag.
published=$(gh release list --exclude-drafts --exclude-pre-releases --limit 100 --json tagName --jq '.[].tagName')
if [[ -n "$published" ]]; then
  newest=$(printf '%s\n' "$published" "$tag" | sort -V | tail -1)
  if [[ "$newest" != "$tag" ]] || grep -Fxq "$tag" <<< "$published"; then
    echo "Tag $tag must be newer than all published stable releases" >&2
    exit 1
  fi
fi

out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
for suffix in '' -toolchain; do
  ref="$image:$tag$suffix"
  [[ $(docker inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$ref") == "$revision" ]]
  archive="$out/gitlab-claude-webhook-$tag$suffix-linux-amd64.tar.gz"
  docker save "$ref" | gzip -1 > "$archive"
  if (( $(stat -c %s "$archive") >= 2147483648 )); then
    echo "Archive too large for a GitHub Release asset" >&2
    exit 1
  fi
done
(cd "$out" && sha256sum ./*.tar.gz > SHA256SUMS)

echo "$GH_TOKEN" | docker login ghcr.io -u "$GITHUB_ACTOR" --password-stdin
trap 'docker logout ghcr.io; rm -rf "$out"' EXIT
declare -A digests
push_image() {
  local ref=$1 digest
  docker push "$ref" >&2 || return 1
  digest=$(docker buildx imagetools inspect "$ref" | awk '$1 == "Digest:" {print $2}')
  [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]] || return 1
  echo "$digest"
}
for variant in standard toolchain; do
  suffix=""
  if [[ "$variant" == toolchain ]]; then suffix=-toolchain; fi
  digests[$variant]=$(push_image "$image:$tag$suffix")
done
for variant in standard toolchain; do
  suffix=""
  if [[ "$variant" == toolchain ]]; then suffix=-toolchain; fi
  docker tag "$image:$tag$suffix" "$image:latest$suffix"
  digest=$(push_image "$image:latest$suffix")
  [[ "$digest" == "${digests[$variant]}" ]]
done

{
  if [[ -f "docs/releases/$tag.md" ]]; then
    cat "docs/releases/$tag.md"
    echo
  fi
  echo '## Linux amd64 images'
  echo
  echo '| Variant | GHCR | Digest |'
  echo '| --- | --- | --- |'
  printf '| Standard | `%s:%s` | `%s` |\n' "$image" "$tag" "${digests[standard]}"
  printf '| Toolchain | `%s:%s-toolchain` | `%s` |\n' "$image" "$tag" "${digests[toolchain]}"
  echo
  echo 'For offline use, download the desired archive and SHA256SUMS, then run the following in the download directory.'
  echo
  echo '```sh'
  echo 'sha256sum -c SHA256SUMS --ignore-missing'
  printf 'docker load -i gitlab-claude-webhook-%s-linux-amd64.tar.gz\n' "$tag"
  echo '```'
} > "$out/notes.md"
gh release create "$tag" --verify-tag --title "GitLab Claude Webhook $tag" \
  --notes-file "$out/notes.md" "$out"/*.tar.gz "$out/SHA256SUMS"
