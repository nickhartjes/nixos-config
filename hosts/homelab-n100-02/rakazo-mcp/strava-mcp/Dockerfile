# Strava MCP for Rakazo: r-huijts/strava-mcp (stdio only) behind supergateway,
# which serves it as Streamable HTTP on :8000/mcp. Bump both versions here and
# the image tag in ../compose.yml together.
FROM node:24-bookworm-slim

RUN npm install --global --omit=dev \
      @r-huijts/strava-mcp-server@1.5.0 \
      supergateway@4.5.0 \
  && npm cache clean --force

COPY --chmod=0755 entrypoint.sh /usr/local/bin/strava-mcp-entrypoint

# The token volume mounts here. Docker copies this directory's owner and mode
# into a new named volume, so without it the volume is root-owned and node
# can't write the token file.
RUN install -d -o node -g node -m 0700 /home/node/.config/strava-mcp

USER node
ENV HOME=/home/node
EXPOSE 8000
ENTRYPOINT ["/usr/local/bin/strava-mcp-entrypoint"]
