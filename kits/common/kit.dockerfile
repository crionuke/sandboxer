# syntax=docker/dockerfile:1

# ---- stage: mise ----
FROM docker.io/jdxcode/mise:2026.11.0-debian@sha256:294f2f1e29c0755bca7835a26e52a99eee0522381259c0be5834eaacc07a64c6 AS mise-tools
ENV MISE_DATA_DIR=/usr/local/share/mise MISE_CONFIG_DIR=/tmp/mise-config MISE_CACHE_DIR=/tmp/mise-cache
COPY mise/install_tools.sh rootfs/opt/mise/tool_versions.env /tmp/mise/
RUN bash /tmp/mise/install_tools.sh /tmp/mise/tool_versions.env

# ---- stage: plugins ----
FROM docker.io/sbx/claude AS plugin-list
COPY plugins/plugin_list.sh rootfs/etc/claude-code/managed-settings.d/50-sandboxer.json /tmp/
RUN bash /tmp/plugin_list.sh /tmp/50-sandboxer.json >/tmp/plugins.txt

FROM docker.io/sbx/claude AS seed
USER root
ENV PATH=/home/agent/.local/bin:${PATH}
ENV HOME=/tmp/seed-home CLAUDE_CODE_PLUGIN_CACHE_DIR=/opt/sandboxer/seed
COPY plugins/install_plugins.sh /tmp/
COPY --from=plugin-list /tmp/plugins.txt /tmp/
RUN mkdir -p "${HOME}" "${CLAUDE_CODE_PLUGIN_CACHE_DIR}" \
    && bash /tmp/install_plugins.sh /tmp/plugins.txt user \
    && chmod -R go+rX,go-w "${CLAUDE_CODE_PLUGIN_CACHE_DIR}"

# ---- final image ----
FROM docker.io/sbx/claude
USER root

# ---- block: mise ----
COPY --from=mise-tools /usr/local/bin/ /usr/local/bin/
COPY --from=mise-tools /usr/local/share/mise/installs/ /usr/local/share/mise/installs/
COPY --from=mise-tools /etc/mise/ /etc/mise/

# ---- block: plugins ----
COPY --from=seed /opt/sandboxer/seed /opt/sandboxer/seed
ENV CLAUDE_CODE_PLUGIN_SEED_DIR=/opt/sandboxer/seed

# ---- block: rootfs ----
COPY rootfs/ /

USER agent
WORKDIR /home/agent/workspace
ENTRYPOINT ["claude", "--dangerously-skip-permissions"]
CMD []
