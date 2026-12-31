# Cinara's webOS toolchain: LG's flutter-webos devcontainer image plus Node 20.
# LG's image installs Node 16, but the webOS CLI it installs (@webos-tools/cli
# 3.2.x, which flutter-webos needs as ares >= 3.2.4) refuses to run below
# Node 20, so `flutter-webos build webos` compiles and then fails to package.
ARG BASE_IMAGE=flutter_webos:3.47.9-webos26
FROM ${BASE_IMAGE}
USER root
RUN curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y nodejs \
    && apt-get clean && rm -rf /var/lib/apt/lists/*
USER vscode
RUN npm install -g @webos-tools/cli && ares -V && node -v
