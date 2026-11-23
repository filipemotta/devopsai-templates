FROM debian:12-slim
ARG ANT_VERSION=2.7.1
ARG TARGETARCH
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl jq \
 && ARCH=$([ "$TARGETARCH" = "arm64" ] && echo arm64 || echo amd64) \
 && curl -fsSL "https://github.com/anthropics/anthropic-cli/releases/download/v${ANT_VERSION}/ant_${ANT_VERSION}_linux_${ARCH}.tar.gz" \
      | tar -xz -C /usr/local/bin ant \
 && rm -rf /var/lib/apt/lists/* \
 && useradd -u 10001 -M -d /tmp rightsizing
COPY rightsizing-scan.sh /opt/rightsizing/rightsizing-scan.sh
USER 10001
WORKDIR /workspace
ENTRYPOINT ["ant", "beta:worker", "poll", "--workdir", "/workspace"]
