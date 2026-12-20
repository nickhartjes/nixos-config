# Strava MCP for Rakazo: r-huijts/strava-mcp (stdio only) behind supergateway,
# which serves it as Streamable HTTP on :8000/mcp. Bump both versions here and
# the image tag in ../compose.yml together.
FROM node:24-bookworm-slim

RUN npm install --global --omit=dev \
      @r-huijts/strava-mcp-server@1.5.0 \
      supergateway@4.5.0 \
  && npm cache clean --force

COPY --chmod=0755 entrypoint.sh /usr/local/bin/strava-mcp-entrypoint

USER node
ENV HOME=/home/node
EXPOSE 8000
ENTRYPOINT ["/usr/local/bin/strava-mcp-entrypoint"]
