# macOS runners ship bash 3.2. This image runs the bats suite under it:
#   docker build -t bats-bash-3.2 tests/bash-3.2
#   docker run --rm -v "$PWD:/src:ro" bats-bash-3.2
FROM bash:5.3@sha256:589adbc588d8ef3c1ec3c68333faf4baf5dccb65d3cb50f6cf3d78cad2d6e1b0
# The image is Alpine 3.22; bump jq's pin with the image digest.
RUN apk add --no-cache jq=1.8.2-r0
WORKDIR /src
ENTRYPOINT ["tests/lib/bats-core/bin/bats"]
CMD ["tests"]
