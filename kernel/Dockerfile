FROM debian:bookworm
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
    git make bc bison flex gcc libc6-dev libssl-dev libelf-dev cpio kmod gcc-aarch64-linux-gnu \
    libc6-dev-arm64-cross python3 python3-cryptography openssl rsync file device-tree-compiler \
    xz-utils ca-certificates curl patch >/dev/null
