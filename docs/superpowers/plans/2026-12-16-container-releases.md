# Versioned webhook releases implementation plan

Implement the [release design](../specs/2026-12-16-container-releases-design.md) with Node.js, Docker and GitHub Actions.

## Version and HTTP contract

- [ ] Assert that `/`, `/health` and authenticated `/api/admin/status` return the package version in `src/__tests__/runtimeConfigIntegration.test.ts`. Verify the old constants fail after bumping to 1.0.1.
- [ ] Read the root manifest in `src/server/webhookServer.ts` and `src/admin/adminRoutes.ts`. Check root and frontend manifests and lockfiles against stable version tags. Verify with `npm run type-check` and `npm test -- --runInBand`.

## Images and publication

- [ ] Exercise the standard and toolchain image definitions with `bash scripts/verify-runtime-hardening.sh` and `bash scripts/verify-review-skill-image-fixtures.sh`. Test health checks and both CLI binaries in isolated containers. Keep existing Compose volume mappings available.
- [ ] Validate the release workflow and test tag mismatches. Document pull, offline install and release commands in `README.md`.
- [ ] Merge the tested PR, push the annotated tag on the merge commit and verify both GHCR versions, rolling tags and GitHub Release downloads.
