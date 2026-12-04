# macOS runners ship bash 3.2. This image runs the bats suite under it:
#   docker build -t bats-bash-3.2 tests/bash-3.2
#   docker run --rm -v "$PWD:/src:ro" bats-bash-3.2
FROM bash:3.2@sha256:2556c2da19c32c1614d318645c73a7bf64d38be21cf69e98e3ca51f053983719
# The image is Alpine 3.22; bump jq's pin with the image digest.
RUN apk add --no-cache jq=1.8.2-r0
WORKDIR /src
ENTRYPOINT ["tests/lib/bats-core/bin/bats"]
CMD ["tests"]
