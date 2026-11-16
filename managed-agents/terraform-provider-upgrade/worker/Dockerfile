# Dockerfile (upgrade-runner). Same base as terraform-drift's drift-runner, two differences:
# no provider mirror (the job is to download NEW versions) and tflint with its plugins baked in.
FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends bash ca-certificates curl git jq \
 && rm -rf /var/lib/apt/lists/*
# Pinned binaries, downloaded and checksum-verified by the image build pipeline:
# terraform 1.17.2, tflint v0.66.0, ant (Anthropic CLI)
COPY bin/terraform bin/tflint bin/ant /usr/local/bin/
# tflint plugins installed at build time (tflint --init with the repo's .tflint.hcl),
# so the sandbox never needs GitHub egress for plugins
COPY tflint-plugins/ /opt/tflint-plugins/
ENV TFLINT_PLUGIN_DIR=/opt/tflint-plugins
COPY provider-scan.sh upgrade-check.sh /opt/upgrade/
RUN useradd -u 1000 -m upgrade && mkdir -p /workspace && chown upgrade /workspace
USER upgrade
ENTRYPOINT ["ant", "beta:worker", "run", "--workdir", "/workspace"]
