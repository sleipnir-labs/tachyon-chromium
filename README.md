# Tachyon Browser

Tachyon is a small patch set over ungoogled-chromium. It adds the Tachyon name and logo and reduces corner radii on the Linux browser UI. Chromium and the upstream patch stacks are fetched at build time. [ungoogled-chromium](https://github.com/ungoogled-software/ungoogled-chromium)

The initial base is Chromium **158.0.8127.88**, with the **158.0.8127.88-1** tags from both [ungoogled-chromium](https://github.com/ungoogled-software/ungoogled-chromium/releases/tag/158.0.8127.88-1) and [Portable Linux](https://github.com/ungoogled-software/ungoogled-chromium-portablelinux/tree/158.0.8127.88-1).

## Hosted build

Run **Build Tachyon Linux** from the Actions tab and supply a tag shared by both upstream repositories. The workflow verifies their revision pairing and fetches the official lite source archive using the upstream download manifest. It uses the Portable Linux Debian trixie-slim builder and the upstream pruning, patching, domain substitution, toolchain and GN setup. Tachyon adds its patch series and branding before generation. The Portable Linux GN flags include `is_official_build=true` and `symbol_level=0`.

Preparation saves the source tree, toolchain and GN output, plus the Docker image as a separate artifact. Up to ten jobs restore the tree at the same container path and resume Ninja. Each compile slice has a 260-minute soft limit with a grace period for Ninja to save progress. A real compile error stops the workflow. On success a separate job packages the Linux build. The release job publishes `tachyon-browser-<version>-x86_64_linux.tar.xz` and its `.sha256` file. The version includes the ungoogled-chromium revision. Run `sha256sum -c tachyon-browser-<version>-x86_64_linux.tar.xz.sha256` beside the archive, then extract it and start `chrome-wrapper`.

### Runner limits

GitHub documents a six-hour job cap and four CPUs, 16 GB RAM and 14 GB SSD storage for standard public x86-64 Linux runners. The workflow removes preinstalled SDKs to reclaim disk. Source, toolchains, Docker layers, objects and compressed checkpoints still compete for disk, and links can exhaust memory. The job also needs time to restore and upload each checkpoint. A timeout during transfer, insufficient disk, expired artifacts or exhausting all ten compile slices can stop a build. Use the local build in those cases. [Runner specs](https://docs.github.com/en/actions/how-tos/write-workflows/choose-where-workflows-run/choose-the-runner-for-a-job) · [Actions limits](https://docs.github.com/en/actions/reference/limits)

Checkpoints are run-scoped artifacts retained for seven days. Compressed tree archives are split into 1 GiB files. Artifacts preserve generated files, objects and Ninja state without relying on the shared 10 GB default Actions cache. Artifact storage and transfer remain dependencies. The upstream CI uses this same general full-tree checkpoint approach. Each published release asset must be smaller than 2 GiB. [Portable Linux CI](https://github.com/ungoogled-software/ungoogled-chromium-portablelinux/blob/158.0.8127.88-1/.github/workflows/build-steps.yml) · [Release asset limits](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases#storage-and-bandwidth-quotas)

## Automatic rebases

The daily check looks at the latest numeric ungoogled-chromium tag and waits for its matching Portable Linux tag. It skips versions already requested in recent build runs. The check extracts the patch inputs from the official lite archive and applies the core, Portable Linux and Tachyon series in order. A clean result dispatches a build through `GITHUB_TOKEN`. A patch failure opens one issue per tag with diagnostics and a link to the full log. Network or tooling errors fail the check and appear in its Actions log.

To retry a tag after fixing a patch, run **Check an ungoogled-chromium rebase** manually. Patches use the original Chromium paths and keep visual changes focused on their respective controls. A clean patch application verifies textual compatibility. Compilation and checking the resulting browser remain separate steps.

Branding edits the English source strings. A changed message can fall back to English until its translations are updated.

## Tachyon patch series

The patches apply in the order recorded in [patches/series](patches/series).

- `001`–`006` square off the toolbar, tabs, address bar, suggestions popup, toolbar buttons, and bookmark buttons.
- `007` applies Tachyon's light and dark palettes to the browser chrome. Custom themes and high-contrast modes keep Chromium's own color handling.
- `008` enables native vertical tabs by default and disables hover expansion by default. Regular tab rows are 34 DIP tall, and the collapsed rail is 52 DIP wide.
- `009` redraws navigation, menu, bookmark, and tab icons with square caps.

## Local fallback

On an x86-64 Linux machine, install Bash, curl, an authenticated GitHub CLI, Docker with Buildx, GNU tar, xz and standard GNU coreutils. Run from the checkout:

```sh
./scripts/local-build.sh 158.0.8127.88-1
```

The script uses the same preparation and packaging steps and runs Ninja with `-j2` at lower CPU priority. Re-run the command to continue a partially compiled tree. Outputs go to `dist/`. For planning, start with at least 100 GB free on the filesystems holding the checkout and Docker data and 16 GB RAM. These are estimates, and the linker can need more memory. Plan for many hours or longer than a day on a slow machine.
