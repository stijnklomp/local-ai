# syntax=docker/dockerfile:1.29.0@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# Docker's published shell workload supplies the sbx platform floor: bash,
# the agent user (uid 1000), git, a CA store, Node 24, npm, Docker and gh.
# It is a regular public image on Docker Hub, so local builds need no DHI
# registry login. The inherited com.docker.sandboxes.start-docker label is
# what asks the current sbx runtime to start Docker; dockerd@1 support is not
# verified by sbx 0.56.0. Pinned to the 2026-12-11 build (tag
# 20261211-6ebceacf01903b57db212148dc476e460d6dccf0).
FROM docker.io/sbx/shell-image@sha256:c36e40194d01b9f806fe334379cb639f369eee23ee9d9563a85dca01ca4fc71b

ARG OPENCODE_VERSION
ARG AGENTMEMORY_VERSION

USER root

# OpenCode 2 is distributed as @opencode/cli, separately from the v1
# opencode-ai package, so there is no v1 install to remove. Run npm with a
# root-only HOME so no root-owned cache lands in the agent's home. npm's
# postinstall copies the matching platform binary into place.
RUN export HOME=/root \
 && npm install -g \
      "@opencode/cli@${OPENCODE_VERSION}" \
      "@agentmemory/agentmemory@${AGENTMEMORY_VERSION}" \
      --no-fund --no-audit \
 && opencode --version | grep -Fq "${OPENCODE_VERSION}" \
 && agentmemory --version 2>/dev/null | grep -Fq "${AGENTMEMORY_VERSION}" \
 && rm -rf /root/.npm /root/.cache

# sbx launches the agent under bash and sources BASH_ENV, so this block is
# the one place that turns the read-only host mount into runtime environment:
# the host config path, the agentmemory API secret and the optional websearch
# provider keys. The values stay on the host; only this logic is baked in.
RUN cat >> /etc/sandbox-persistent.sh <<'EOF'

# opencode-sandbox: read host-side settings from the read-only config mount.
if [ -n "${OPENCODE_SANDBOX_HOST_HOME:-}" ]; then
  export OPENCODE_CONFIG="$OPENCODE_SANDBOX_HOST_HOME/.config/opencode/opencode.json"
  if [ -r "$OPENCODE_SANDBOX_HOST_HOME/.config/opencode/agentmemory-secret" ]; then
    AGENTMEMORY_SECRET=$(cat "$OPENCODE_SANDBOX_HOST_HOME/.config/opencode/agentmemory-secret")
    export AGENTMEMORY_SECRET
  fi
  if [ -r "$OPENCODE_SANDBOX_HOST_HOME/.config/opencode/websearch.env" ]; then
    set -a
    . "$OPENCODE_SANDBOX_HOST_HOME/.config/opencode/websearch.env"
    set +a
  fi
fi
EOF

# agentmemory 0.9.35+ refuses to send AGENTMEMORY_SECRET over plain HTTP to a
# host that is not loopback. The entrypoint exposes the host server on the
# sandbox loopback so the MCP client and capture plugin can use that URL.
COPY scripts/agentmemory-loopback-proxy.mjs /usr/local/lib/agentmemory-loopback-proxy.mjs
RUN cat > /usr/local/bin/opencode-sandbox-entrypoint <<'EOF'
#!/bin/sh
set -eu
node /usr/local/lib/agentmemory-loopback-proxy.mjs >>/tmp/agentmemory-forward.log 2>&1 &
exec opencode "$@"
EOF
RUN chmod 0755 /usr/local/bin/opencode-sandbox-entrypoint

# The agentmemory MCP client and the capture plugin both read this URL.
ENV AGENTMEMORY_URL=http://127.0.0.1:3111

USER agent
WORKDIR /home/agent/workspace
# The base's CMD is "-l" for its bash entrypoint; clear it so the launch
# command is exactly the entrypoint (plus any agent arguments after --).
ENTRYPOINT ["/usr/local/bin/opencode-sandbox-entrypoint"]
CMD []
