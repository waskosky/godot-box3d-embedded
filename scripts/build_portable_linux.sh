#!/usr/bin/env bash
# Rebuild the Linux x86_64 distribution library from the committed tree.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
image=quay.io/pypa/manylinux_2_28_x86_64@sha256:70ef1f19865cfe172f19bc340a8937d119f29a00822803ae3f1880a6e5ae4de7
wheel_sha=a4c3b434330e2d7d975002fd6783284ba348bf394db94c8f83fdc5bf69cdb8d7
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Do not mount the checkout, Git metadata or local build products in the image.
git archive HEAD SConstruct godot_cpp_build_profile.json src dependencies.lock | tar -x -C "$work"
# shellcheck disable=SC1091
source "$work/dependencies.lock"
test "$(git rev-parse HEAD:box3d)" = "$BOX3D_REF"
test "$(git rev-parse HEAD:godot-cpp)" = "$GODOT_CPP_REF"
mkdir "$work/box3d" "$work/godot-cpp"
git -C box3d archive "$BOX3D_REF" src include | tar -x -C "$work/box3d"
git -C godot-cpp archive "$GODOT_CPP_REF" | tar -x -C "$work/godot-cpp"

python3 -m pip download --no-deps --only-binary=:all: "SCons==$SCONS_VERSION" -d "$work"
wheel="$work/SCons-$SCONS_VERSION-py3-none-any.whl"
printf '%s  %s\n' "$wheel_sha" "$wheel" | sha256sum -c -
unzip -q "$wheel" -d "$work/scons"
docker run --rm --platform linux/amd64 --network none \
	--user "$(id -u):$(id -g)" --cap-drop ALL --security-opt no-new-privileges \
	--volume "$work:/src" --workdir /src --env PYTHONPATH=/src/scons \
	--env SOURCE_DATE_EPOCH=1704067200 "$image" \
	/opt/python/cp312-cp312/bin/python -m SCons -j2 platform=linux \
	target=template_release arch=x86_64 use_static_cpp=yes

library="$work/bin/linux/libgodot-box3d.linux.template_release.x86_64.so"
readelf -d "$library" > "$work/dynamic"
if grep -E 'NEEDED.*libstdc\+\+' "$work/dynamic"; then
	echo 'Unexpected dynamic C++ runtime dependency.' >&2
	exit 1
fi
max_version=$(readelf --version-info "$library" | grep -Eo 'GLIBC_[0-9.]+' | sort -V | tail -1)
printf 'Highest required glibc version: %s\n' "$max_version"
test "$(printf '%s\n' "$max_version" GLIBC_2.28 | sort -V | tail -1)" = GLIBC_2.28
mkdir -p build/portable-linux
install -m 755 "$library" build/portable-linux/libgodot-box3d.so
sha256sum build/portable-linux/libgodot-box3d.so
