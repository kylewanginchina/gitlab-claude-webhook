#!/usr/bin/env bash
# Build and smoke-test both local images before granting registry access.
set -euo pipefail
cd "$(dirname "$0")/.."

repository="${GITHUB_REPOSITORY:-kylewanginchina/gitlab-claude-webhook}"
image="ghcr.io/${repository,,}"
tag=$(node scripts/release-version.cjs "$@")
revision=$(git rev-parse HEAD)

smoke_test() (
  ref=$1
  container=$(docker run --detach --network none --health-interval 2s \
    -e PORT=3401 -e GITLAB_TOKEN=local -e WEBHOOK_SECRET=local \
    -e ANTHROPIC_AUTH_TOKEN=local -e ADMIN_TOKEN=local "$ref")
  trap 'docker rm -f "$container" >/dev/null' EXIT
  for attempt in {1..30}; do
    state=$(docker inspect --format '{{if .State.Running}}{{.State.Health.Status}}{{else}}exited{{end}}' "$container")
    [[ "$state" == starting ]] || break
    sleep 2
  done
  if [[ "$state" != healthy ]]; then
    docker logs "$container"
    exit 1
  fi

  docker exec -i "$container" node --input-type=module - "${tag#v}" <<'NODE'
import assert from 'node:assert/strict';
import { query } from '@anthropic-ai/claude-agent-sdk';
import { Codex } from '@openai/codex-sdk';
assert.equal(typeof query, 'function');
assert.equal(typeof Codex, 'function');
assert.equal(process.getuid(), 1001);
for (const path of ['/', '/health', '/api/admin/status', '/admin']) {
  const res = await fetch('http://127.0.0.1:3401' + path, { headers: { 'X-Admin-Key': 'local' } });
  assert.equal(res.status, 200, path);
  if (path !== '/admin') assert.equal((await res.json()).version, process.argv[2], path);
}
NODE
  docker exec "$container" sh -ec '
    test -s review-skills/skills/mr-review-core/SKILL.md
    node_modules/.bin/codex --version
    node_modules/@anthropic-ai/claude-agent-sdk-linux-x64*/claude --version
  '
  if [[ "$ref" == *-toolchain ]]; then
    docker exec "$container" sh -ec 'go version && cargo --version && protoc --version'
  fi
)

bash scripts/verify-runtime-hardening.sh
bash scripts/verify-review-skill-image-fixtures.sh
for variant in standard toolchain; do
  file=Dockerfile
  ref="$image:$tag"
  if [[ "$variant" == toolchain ]]; then
    file=Dockerfile.toolchain
    ref="$ref-toolchain"
  fi
  docker build --platform linux/amd64 -f "$file" -t "$ref" \
    --label "org.opencontainers.image.source=https://github.com/$repository" \
    --label "org.opencontainers.image.revision=$revision" \
    --label "org.opencontainers.image.version=${tag#v}" \
    --label "org.opencontainers.image.title=GitLab Claude Webhook ($variant)" .
  smoke_test "$ref"
done
