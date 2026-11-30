#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
build_dir=${1:-"$here/build"}
mkdir -p "$build_dir"
build_dir=$(cd "$build_dir" && pwd)
revision=e257a09527062bfb986b6e5e0780839b6cbd5b71
if [[ ! -d "$build_dir/doomgeneric/.git" ]]; then
  git clone https://github.com/ozkl/doomgeneric.git "$build_dir/doomgeneric"
fi
git -C "$build_dir/doomgeneric" checkout --detach "$revision"
cd "$build_dir/doomgeneric/doomgeneric"
read -ra objects <<< "$(sed -n 's/^SRC_DOOM = //p' Makefile)"
sources=()
for object in "${objects[@]}"; do
  [[ $object == doomgeneric_xlib.o ]] || sources+=("${object%.o}.c")
done
cc=${WASI_SDK_PATH:?Set WASI_SDK_PATH to a WASI SDK installation}/bin/clang
"$cc" --target=wasm32-wasip1 -mexec-model=reactor -Oz -flto \
  -D_DEFAULT_SOURCE -DCMAP256 -DDOOMGENERIC_RESX=320 -DDOOMGENERIC_RESY=200 \
  -Wno-incompatible-function-pointer-types -I. "${sources[@]}" "$here/platform.c" "$here/libc.c" \
  -Wl,--export=wc_main -Wl,--strip-all -lm -o "$build_dir/doom.wasm"
printf 'Built %s\n' "$build_dir/doom.wasm"
