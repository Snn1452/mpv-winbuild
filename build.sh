#!/bin/bash
set -x
set -e

main() {
    gitdir=$(pwd)
    clang_root=$(pwd)/clang_root
    buildroot=$(pwd)
    srcdir=$(pwd)/src_packages
    local target=$1
    compiler=$2
    simple_package=$3

    prepare
    if [ "$target" == "32" ]; then
        package "32" 
    elif [ "$target" == "64" ]; then
        package "64"
    elif [ "$target" == "64-v3" ]; then
        package "64-v3"
    elif [ "$target" == "aarch64" ]; then
        package "aarch64"
    elif [ "$target" == "all-64" ]; then
        package "64"
        package "64-v3"
        package "aarch64"
    elif [ "$target" == "all" ]; then
        package "32"
        package "64"
        package "64-v3"
        package "aarch64"
    else
        printf 'Unsupported build target: %s\\n' "$target" >&2
        return 1
    fi
    rm -rf ./release/mpv-packaging-master
}

package() {
    local bit=$1
    if [ $bit == "32" ]; then
        local arch="i686"
    elif [ $bit == "64" ]; then
        local arch="x86_64"
    elif [ $bit == "64-v3" ]; then
        local arch="x86_64"
        local gcc_arch="-DGCC_ARCH=x86-64-v3"
        local x86_64_level="-v3"
    elif [ $bit == "aarch64" ]; then
        local arch="aarch64"
    fi

    build $bit $arch $gcc_arch
    zip $bit $arch $x86_64_level
    sudo rm -rf $buildroot/build$bit/mpv-*
    sudo chmod -R a+rwx $buildroot/build$bit
}

build() {
    local bit=$1
    local arch=$2
    local gcc_arch=$3
    
    if [ "$compiler" == "clang" ]; then
        clang_option=(-DCMAKE_INSTALL_PREFIX=$clang_root -DMINGW_INSTALL_PREFIX=$buildroot/build$bit/install/$arch-w64-mingw32 -DCLANG_PACKAGES_LTO=ON)
    fi
    cmake -Wno-dev --fresh -DTARGET_ARCH=$arch-w64-mingw32 $gcc_arch -DCOMPILER_TOOLCHAIN=$compiler "${clang_option[@]}" $extra_option -DENABLE_CCACHE=ON -DSINGLE_SOURCE_LOCATION=$srcdir -DRUSTUP_LOCATION=$buildroot/install_rustup -G Ninja -H$gitdir -B$buildroot/build$bit

    # Cached source checkouts keep their original remote; update MuJS before Ninja runs its forced Git update.
    local mujs_source="$srcdir/mujs"
    local mujs_repository="https://github.com/ArtifexSoftware/mujs.git"
    if git -C "$mujs_source" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        if git -C "$mujs_source" remote get-url origin >/dev/null 2>&1; then
            git -C "$mujs_source" remote set-url origin "$mujs_repository"
        else
            git -C "$mujs_source" remote add origin "$mujs_repository"
        fi
        git -C "$mujs_source" config http.version HTTP/1.1
        echo "MuJS source remote: $(git -C "$mujs_source" remote get-url origin)"
    fi

    if ! ninja -C "$buildroot/build$bit" download; then
        echo "Dependency download failed; retrying once..." >&2
        ninja -C "$buildroot/build$bit" download
    fi

    if [ "$compiler" == "gcc" ]; then
        local cross_gcc="$buildroot/build$bit/install/bin/cross-gcc"
        if [[ ! -x "$cross_gcc" ]] || ! "$cross_gcc" --version >/dev/null 2>&1; then
            ninja -C "$buildroot/build$bit" gcc
            rm -rf "$buildroot/build$bit/toolchain"
        fi
    elif [ "$compiler" == "clang" ]; then
        local clang_bin="$clang_root/bin/clang"
        if [[ ! -x "$clang_bin" ]] || ! "$clang_bin" --version >/dev/null 2>&1; then
            ninja -C "$buildroot/build$bit" llvm && ninja -C "$buildroot/build$bit" llvm-clang
        fi
    fi

    local cargo_bin="$buildroot/install_rustup/.cargo/bin/cargo"
    if [[ ! -x "$cargo_bin" ]] || ! "$cargo_bin" --version >/dev/null 2>&1; then
        ninja -C "$buildroot/build$bit" rustup-fullclean
        ninja -C "$buildroot/build$bit" rustup
    fi
    ninja -C $buildroot/build$bit update
    ninja -C $buildroot/build$bit mpv-fullclean
    
    ninja -C $buildroot/build$bit mpv

    if [ -n "$(find $buildroot/build$bit -maxdepth 1 -type d -name "mpv*$arch*" -print -quit)" ] ; then
        echo "Successfully compiled $bit-bit. Continue"
    else
        echo "Failed compiled $bit-bit. Stop"
        exit 1
    fi
    
    ninja -C "$buildroot/build$bit" cargo-clean || echo "Warning: cargo cache cleanup failed; build output is already ready." >&2
}

zip() {
    local bit=$1
    local arch=$2
    local x86_64_level=$3

    mv $buildroot/build$bit/mpv-* $gitdir/release
    if [ "$simple_package" != "true" ]; then
        cd $gitdir/release/mpv-packaging-master
        cp -r ./mpv-root/* ../mpv-$arch$x86_64_level*
    fi
    cd $gitdir/release
    for dir in ./mpv*$arch$x86_64_level*; do
        if [ -d $dir ]; then
            7z a -m0=lzma2 -mx=9 -ms=on $dir.7z $dir/* -x!*.7z
            rm -rf $dir
        fi
    done
    cd ..
}

download_mpv_package() {
    local package_commit="2f17ff1730874711e3bc89fb97a4e75eb0322dec"
    local package_dir="mpv-packaging-${package_commit}"
    local package_url="https://codeload.github.com/zhongfly/mpv-packaging/zip/${package_commit}"

    if [ -e mpv-packaging.zip ]; then
        echo "Package exists. Check pinned revision.."
        local_commit=$(unzip -z mpv-packaging.zip | tail +2)
        if [ "$package_commit" != "$local_commit" ]; then
            wget -qO mpv-packaging.zip "$package_url"
        fi
    else
        wget -qO mpv-packaging.zip "$package_url"
    fi

    unzip -o mpv-packaging.zip
    if [ -d "$package_dir" ]; then
        rm -rf mpv-packaging-master
        mv "$package_dir" mpv-packaging-master
    fi
}

prepare() {
    mkdir -p ./release
    if [ "$simple_package" != "true" ]; then
        cd ./release
        download_mpv_package
        cd ./mpv-packaging-master
        cd ../..
    fi
}

while getopts t:c:s:e: flag
do
    case "${flag}" in
        t) target=${OPTARG};;
        c) compiler=${OPTARG};;
        s) simple_package=${OPTARG};;
        e) extra_option=${OPTARG};;
    esac
done

main "${target:-all-64}" "${compiler:-gcc}" "${simple_package:-false}"
