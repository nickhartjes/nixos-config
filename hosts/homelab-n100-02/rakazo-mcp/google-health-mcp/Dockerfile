# Google Health (Fitbit) MCP for Rakazo: davidmosiah/google-health-mcp. Its own
# HTTP mode only binds loopback, so supergateway serves the stdio server as
# Streamable HTTP on :8000/mcp. Bump both versions here and the image tag in
# ../compose.yml together.
FROM node:24-bookworm-slim

RUN npm install --global --omit=dev \
      google-health-mcp-unofficial@0.8.0 \
      supergateway@4.5.0 \
  && npm cache clean --force

COPY --chmod=0755 entrypoint.sh /usr/local/bin/google-health-mcp-entrypoint

# The token volume mounts here. Docker copies this directory's owner and mode
# into a new named volume, so node can write the token file.
RUN install -d -o node -g node -m 0700 /home/node/.google-health-mcp

USER node
ENV HOME=/home/node
EXPOSE 8000
ENTRYPOINT ["/usr/local/bin/google-health-mcp-entrypoint"]
