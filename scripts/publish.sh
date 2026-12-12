#!/usr/bin/env bash
set -euo pipefail
version=$(realpath "$(dirname "$0")/version")
cd "${1:?build directory}"
repo="ghcr.io/${GITHUB_REPOSITORY,,}"
tag=${GITHUB_REF_NAME:?}
(cd assets && sha256sum -c SHA256SUMS)
mkdir installer
docker run --rm --platform linux/amd64 --user "$(id -u):$(id -g)" \
    -v "$PWD/assets/vmlinuz:/usr/install/amd64/vmlinuz:ro" \
    -v "$PWD/assets/initramfs.xz:/usr/install/amd64/initramfs.xz:ro" \
    -v "$PWD/installer:/out" "$("$version" imager)" installer --arch amd64 \
    --base-installer-image "$("$version" installer_base)"
test -s installer/installer-amd64.tar

for image in kernel imager; do
    base=scratch
    context=kernel
    copy='COPY . /'
    if [[ $image == imager ]]; then
        base=$("$version" imager)
        context=assets
        copy='COPY vmlinuz initramfs.xz /usr/install/amd64/'
    fi
    docker buildx build --platform linux/amd64 --push --provenance=mode=max \
        --label "org.opencontainers.image.source=$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" \
        --tag "$repo/$image:$tag" --metadata-file "$image.json" -f - "$context" <<DOCKERFILE
FROM $base
$copy
DOCKERFILE
    echo "$repo/$image@$(jq -er '."containerimage.digest"' "$image.json")" >> assets/images.txt
done
skopeo copy --digestfile installer.digest docker-archive:installer/installer-amd64.tar "docker://$repo/installer:$tag"
echo "$repo/installer@$(cat installer.digest)" >> assets/images.txt
(cd assets && sha256sum images.txt >> SHA256SUMS)
