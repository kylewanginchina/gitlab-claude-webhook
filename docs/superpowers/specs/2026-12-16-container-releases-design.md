# Versioned webhook releases

One stable Git tag publishes two Linux amd64 images from the same commit. The standard image uses Alpine. The toolchain image adds the Debian build environment, Go, Rust and native tools. Both report the root package version from the service and include the same review skills. Existing local Compose installations keep their original volume names.

The standard image uses `vX.Y.Z` and `latest`. The toolchain image uses `vX.Y.Z-toolchain` and `latest-toolchain` in the same GHCR package. Each release identifies its source commit and image digests. GitHub Release downloads include compressed Docker archives and SHA-256 checksums for hosts without registry access. No npm package is published.

A pull request can build and exercise both images without publishing. A matching stable tag on the default branch runs the same checks before the first push. Only a successful publication of both variants can update the rolling tags and create the release. Deploying to a running service remains a separate operation.
