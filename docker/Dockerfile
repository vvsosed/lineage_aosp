# Build environment for LineageOS / AOSP (lineage-24.0, virtio_x86_64).
# Package list: https://wiki.lineageos.org/libvirt-qemu ("Install the build packages")
FROM ubuntu:24.04

ARG HOST_UID=1000
ARG HOST_GID=1000
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8

RUN apt-get update && apt-get install -y \
      # LineageOS wiki list
      bc bison build-essential ccache curl erofs-utils flex g++-multilib gcc-multilib git git-lfs \
      gnupg gperf imagemagick kmod protobuf-compiler python3-protobuf lib32readline-dev lib32z1-dev \
      libdw-dev libelf-dev libgnutls28-dev lz4 libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop \
      pngcrush rsync schedtool squashfs-tools xsltproc xxd zip zlib1g-dev python-is-python3 \
      # Mesa for the virtio targets (wiki), plus Python modules Mesa's generators import
      meson glslang-tools python3-mako python3-ply python3-yaml python3-packaging python3-pycparser \
      # AOSP's own documented host packages that the wiki list does not cover
      fontconfig libc6-dev-i386 libgl1-mesa-dev libx11-dev x11proto-core-dev unzip \
      # Kernel build and general tooling
      cpio zstd xz-utils python3-pip ca-certificates openssh-client procps less nano wget \
    && rm -rf /var/lib/apt/lists/*

# repo launcher
RUN curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o /usr/local/bin/repo \
    && chmod a+rx /usr/local/bin/repo

# Build user with the host's UID/GID, so files on the bind mounts are owned by you.
RUN set -eux; \
    if getent passwd "${HOST_UID}" >/dev/null; then userdel -r "$(getent passwd "${HOST_UID}" | cut -d: -f1)"; fi; \
    if ! getent group "${HOST_GID}" >/dev/null; then groupadd -g "${HOST_GID}" build; fi; \
    useradd -m -u "${HOST_UID}" -g "${HOST_GID}" -s /bin/bash build

USER build
CMD ["/bin/bash"]
