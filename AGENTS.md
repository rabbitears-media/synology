@./README.md

- DSM runs the package's `spk/scripts/` with bash as `sh`; keep them POSIX
  `#!/bin/sh` that BusyBox `sh` also runs, as `make test-spk` and
  `make test-dsm` check.
- A file that ships in a package is listed in `SHIPPED` in
  `scripts/release-plan.sh`, or changing it makes no release.
- The contact address, wherever one is needed, is
  `dev@legitimate.enterprises`; never an `@rabbitears.media` address.
- Every downloaded input is pinned by SHA-256: server archives by the
  release's `SHA256SUMS`, bundled tools by layer digest in
  `scripts/bundle.sh`. A bundled tool's notice in `licenses/` names its exact
  build.
- Only write succinct comments where necessary to explain intent, invariants
  and side effects when those are non-obvious and cannot be easily inferred
  through analysis of the code.
