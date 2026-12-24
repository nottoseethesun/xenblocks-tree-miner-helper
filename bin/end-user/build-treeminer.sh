#!/usr/bin/env bash
# Builds and tests TreeMiner with everything it needs kept in the project
# folder, two levels up from this script:
#   cuda-12.8/     NVIDIA CUDA toolkit only (the system driver runs the GPU)
#   vcpkg/         C++ library manager; vcpkg-cache/ keeps built libraries
#   tree_miner/    TreeMiner source; the miner lands in tree_miner/build/bin/
# Ninja comes from Homebrew. Everything else runs with a brew-free PATH,
# because gcc would otherwise use brew's linker and could link brew libraries.

set -euo pipefail

readonly NINJA=/home/linuxbrew/.linuxbrew/bin/ninja
readonly CLEAN_PATH=/usr/local/bin:/usr/bin:/bin
readonly USAGE="Usage: ./bin/end-user/build-treeminer.sh [--fresh] [--skip-tests]
  --fresh       delete tree_miner/build first (libraries come back from vcpkg-cache)
  --skip-tests  build only, don't run ctest"

# Runs a command with only the environment the build needs.
in_clean_env() {
    local root=$1
    shift
    env -i HOME="$HOME" USER="${USER:-$(id -un)}" LANG=C.UTF-8 TERM="${TERM:-dumb}" \
        PATH="$CLEAN_PATH" \
        VCPKG_ROOT="$root/vcpkg" \
        VCPKG_DEFAULT_BINARY_CACHE="$root/vcpkg-cache" \
        VCPKG_DISABLE_METRICS=1 \
        "$@"
}

require() {
    local path=$1 hint=$2
    if [[ ! -x $path ]]; then
        echo "missing $path ($hint)" >&2
        return 1
    fi
}

main() {
    local fresh=0 tests=1 arg
    for arg in "$@"; do
        case $arg in
            --fresh) fresh=1 ;;
            --skip-tests) tests=0 ;;
            -h | --help) echo "$USAGE"; return 0 ;;
            *) echo "unknown option: $arg" >&2; echo "$USAGE" >&2; return 2 ;;
        esac
    done

    local root src build cuda
    root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
    src=$root/tree_miner/treeminer
    build=$root/tree_miner/build
    cuda=$root/cuda-12.8

    require "$cuda/bin/nvcc" "CUDA 12.8 toolkit"
    require "$root/vcpkg/vcpkg" "run vcpkg/bootstrap-vcpkg.sh -disableMetrics"
    require "$NINJA" "brew install ninja"

    mkdir -p "$root/vcpkg-cache"
    if ((fresh)); then
        rm -rf "$build"
    fi

    in_clean_env "$root" cmake -S "$src" -B "$build" -G Ninja \
        -DCMAKE_MAKE_PROGRAM="$NINJA" \
        -DCMAKE_TOOLCHAIN_FILE="$root/vcpkg/scripts/buildsystems/vcpkg.cmake" \
        -DVCPKG_OVERLAY_TRIPLETS="$src/custom-triplets" \
        -DVCPKG_TARGET_TRIPLET=x64-linux-static \
        -DVCPKG_HOST_TRIPLET=x64-linux \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_CUDA_COMPILER="$cuda/bin/nvcc" \
        -DCMAKE_CUDA_HOST_COMPILER=/usr/bin/g++ \
        -DCUDAToolkit_ROOT="$cuda"
    in_clean_env "$root" cmake --build "$build" --parallel "$(nproc)"
    if ((tests)); then
        in_clean_env "$root" ctest --test-dir "$build" --output-on-failure
    fi
    echo "Built: $build/bin/xenblocksMiner"
}

main "$@"
