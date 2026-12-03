#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
command=${1:-}
tag=${2:-}
duration=${3:-}
if [[ ! $tag =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]]; then
    echo "Usage: $0 {image|prepare|compile|package|check} <ungoogled-tag> [compile-timeout]" >&2
    exit 2
fi
version=${tag%-*}
if [[ $(uname -m) != x86_64 ]]; then
    echo "Building Tachyon requires an x86_64 Linux host." >&2
    exit 2
fi

core=ungoogled-software/ungoogled-chromium
portable=ungoogled-software/ungoogled-chromium-portablelinux
work=$root/build
image=tachyon-builder:$tag

fetch_repo() {
    local repo=$1 sha=$2 destination=$3 attempt
    mkdir -p "$destination"
    for attempt in 1 2 3; do
        if gh api "repos/$repo/tarball/$sha" |
            tar -xzf - --strip-components=1 -C "$destination"; then
            return 0
        fi
        echo "Could not read $repo archive $sha (attempt $attempt of 3)." >&2
    done
    return 1
}

fetch_upstreams() {
    local destination=$1 portable_sha core_sha submodule_sha
    portable_sha=$(gh api "repos/$portable/commits/$tag" --jq .sha)
    core_sha=$(gh api "repos/$core/commits/$tag" --jq .sha)
    submodule_sha=$(gh api "repos/$portable/git/trees/$portable_sha" \
        --jq '.tree[] | select(.path == "ungoogled-chromium" and .type == "commit") | .sha')
    if [[ -z $core_sha || $submodule_sha != "$core_sha" ]]; then
        echo "Portable Linux tag $tag must point to the matching ungoogled-chromium commit." >&2
        return 1
    fi

    fetch_repo "$portable" "$portable_sha" "$destination"
    fetch_repo "$core" "$core_sha" "$destination/ungoogled-chromium"
    printf '%s\n' "$tag" > "$destination/.tachyon-tag"
}

require_upstreams() {
    if [[ ! -f $work/.tachyon-tag || $(< "$work/.tachyon-tag") != "$tag" ]]; then
        echo "Run scripts/build.sh image $tag first. Move build/ aside to change versions." >&2
        exit 2
    fi
}

run_builder() {
    docker run --rm \
        --user "$(id -u):$(id -g)" --workdir /repo \
        --volume "$work:/repo" --volume "$root:/tachyon:ro" \
        --env CARGO_BUILD_JOBS=2 --env "NINJA_JOBS=${NINJA_JOBS:-2}" \
        "$image" bash /tachyon/scripts/build.sh "$1" "$tag" "$duration"
}

apply_tachyon() {
    local src=$1 patch_path
    while IFS= read -r patch_path || [[ -n $patch_path ]]; do
        [[ -n $patch_path && $patch_path != \#* ]] || continue
        echo "Applying $patch_path"
        patch --batch --forward --fuzz=0 --no-backup-if-mismatch -p1 \
            -d "$src" -i "$root/patches/$patch_path" || return 1
    done < "$root/patches/series"
}

prepare_in_container() {
    # Use the portable Linux toolchain, flags and GN bootstrap from the matching tag.
    . /repo/scripts/shared.sh
    setup_paths
    local fingerprint crubit
    fingerprint=$(find /tachyon/patches /tachyon/branding /tachyon/scripts/build.sh -type f -print0 |
        sort -z | xargs -0 sha256sum | sha256sum)
    local stamp=$_src_dir/.tachyon-prepared
    if [[ -f $stamp && $(< "$stamp") == "$fingerprint" ]]; then
        echo "Using the existing prepared source tree."
        return
    fi

    # A failed or stale preparation may have left a partly patched tree.
    rm -rf -- "$_src_dir"
    mkdir -p "$_src_dir" "$RUSTUP_HOME"
    crubit=$(sed -nE 's/^crubit_rev=.*:-([0-9a-f]{40})\}.*$/\1/p' /repo/scripts/build.sh)
    if [[ ! $crubit =~ ^[0-9a-f]{40}$ ]]; then
        echo "Could not read the portable Linux Crubit revision." >&2
        return 1
    fi

    fetch_sources false false "$crubit"
    rm -rf -- "$_dl_cache"
    apply_patches
    apply_tachyon "$_src_dir"
    /tachyon/branding/apply.sh "$_src_dir"
    apply_domsub
    install_rustup
    write_gn_args
    fix_tool_downloading
    setup_toolchain
    # The installed binding generator is retained under third_party/rust-toolchain.
    rm -rf -- "$_src_dir/crubit/target"
    gn_gen
    printf '%s\n' "$fingerprint" > "$stamp"
}

compile_in_container() {
    . /repo/scripts/shared.sh
    setup_paths
    test -f "$_src_dir/.tachyon-prepared"
    export RUSTC_BOOTSTRAP=1
    export RUSTFLAGS='-Clink-args=-Wl,-z,origin -Clink-args=-Wl,-rpath,$ORIGIN/../lib'
    cd "$_src_dir"
    local -a limit=()
    if [[ -n $duration ]]; then
        limit=(timeout --kill-after=5m --signal=INT "$duration")
    fi
    "${limit[@]}" nice -n 10 ninja -C out/Default "-j$NINJA_JOBS" chrome chromedriver
    test -x "$_out_dir/chrome" && test -x "$_out_dir/chromedriver"
}

check_patches() {
    local scratch archive
    scratch=$(mktemp -d)
    trap "rm -rf -- $(printf '%q' "$scratch")" EXIT
    fetch_upstreams "$scratch/upstream"

    local upstream=$scratch/upstream/ungoogled-chromium
    mkdir -p "$scratch/cache" "$scratch/src"
    # retrieve checks the official hashes before returning.
    python3 "$upstream/utils/downloads.py" retrieve --hide-progress-bar \
        -i "$upstream/downloads.ini" -c "$scratch/cache"
    archive=chromium-$version-lite.tar.xz
    PYTHONPATH="$upstream/utils" python3 "$root/scripts/extract-patch-inputs.py" \
        "$scratch/cache/$archive" "chromium-$version/" "$scratch/src" \
        "$upstream/patches" "$scratch/upstream/patches" "$root/patches"
    command -v patch >/dev/null
    if ! python3 "$upstream/utils/patches.py" apply \
        "$scratch/src" "$upstream/patches" "$scratch/upstream/patches" ||
        ! apply_tachyon "$scratch/src"; then
        find "$scratch/src" -name '*.rej' -type f -print -exec cat {} +
        return 3
    fi
}

package() {
    local output=$work/build/src/out/Default name=tachyon-browser-${tag}-x86_64_linux
    local stage file
    local -a files=(
        chrome chrome_100_percent.pak chrome_200_percent.pak chrome_crashpad_handler
        chromedriver chrome-wrapper icudtl.dat libEGL.so libGLESv2.so libqt5_shim.so
        libqt6_shim.so libvk_swiftshader.so libvulkan.so.1 locales product_logo_48.png
        resources.pak v8_context_snapshot.bin vk_swiftshader_icd.json xdg-mime xdg-settings
    )
    [[ -x $output/chrome && -x $output/chromedriver ]]
    mkdir -p "$root/dist"
    stage=$(mktemp -d "$root/dist/.package.XXXXXX")
    trap "rm -rf -- $(printf '%q' "$stage")" EXIT
    mkdir "$stage/$name"
    for file in "${files[@]}"; do
        cp -a -- "$output/$file" "$stage/$name/"
    done
    tar -C "$stage" -cf - "$name" | xz -T2 -6 > "$stage/$name.tar.xz"
    (cd "$stage" && sha256sum "$name.tar.xz" > "$name.tar.xz.sha256")
    mv -- "$stage/$name.tar.xz" "$stage/$name.tar.xz.sha256" "$root/dist/"
}

case "$command" in
    image)
        if [[ ! -f $work/.tachyon-tag ]]; then
            fetch_upstreams "$work"
        fi
        require_upstreams
        if ! docker image inspect "$image" >/dev/null 2>&1; then
            docker buildx build --load --tag "$image" -f "$work/docker/build.Dockerfile" "$work/docker"
        fi
        ;;
    prepare)
        require_upstreams
        run_builder prepare-in-container
        ;;
    compile)
        require_upstreams
        run_builder compile-in-container
        ;;
    package)
        require_upstreams
        package
        ;;
    check)
        check_patches
        ;;
    prepare-in-container)
        prepare_in_container
        ;;
    compile-in-container)
        compile_in_container
        ;;
    *)
        echo "Unknown build command: $command" >&2
        exit 2
        ;;
esac
