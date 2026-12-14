# Supply-chain security for the pipeline itself

The pipeline that scans our dependencies is itself made of dependencies: GitHub Actions,
the Maven plugins, base images. 2026 gave a real example.

## What happened to trivy-action

- **CVE-2026-26189** (February 2026): command injection in `aquasecurity/trivy-action`
  versions 0.31.0–0.33.1. Fixed in 0.34.0.
- **CVE-2026-33634** (19 March 2026): attackers with stolen credentials force-pushed most
  existing version tags of `aquasecurity/trivy-action` to credential-stealing code, and
  published a malicious Trivy binary v0.69.4. Anyone referencing a tag like `@0.33.1` during the
  exposure window ran the attacker's code inside their CI, with their CI secrets.

A tag such as `@v0.36.0` is a **movable pointer**. A commit SHA is not.

## What we do

1. **Pin third-party actions to a full commit SHA**, with the version as a comment:
   ```yaml
   uses: aquasecurity/trivy-action@<40-char-commit-sha>  # v0.36.0
   ```
   Find the SHA on the action's Releases page (the commit the release tag points to) and replace
   the `@v0.36.0` references in `.github/workflows/*.yml`. Do the same for `azure/login`,
   `opentofu/setup-opentofu` and `terraform-linters/setup-tflint`.
2. **Let Dependabot update the SHAs**: add `.github/dependabot.yml` with the `github-actions`
   ecosystem. Each bump arrives as a pull request that passes through the same gates.
3. **Least-privilege workflow tokens**: every workflow declares `permissions:` explicitly.
4. **No long-lived cloud secrets**: Azure access is OIDC, so a compromised step can't exfiltrate a
   reusable Azure key.
5. **Base images**: build on `gcr.io/distroless/java21-debian13:nonroot`. Pinning it by digest
   (`@sha256:...`) gives reproducible builds; Dependabot's `docker` ecosystem can bump it.

This makes a good viva answer to "how do you trust your security tools?"
