FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# Base tools
RUN apt-get update && apt-get install -y \
    curl wget git jq unzip zip build-essential \
    ca-certificates gnupg lsb-release \
    && rm -rf /var/lib/apt/lists/*

# Node.js 20 - direct binary installation
RUN ARCH=$(dpkg --print-architecture) && \
    if [ "$ARCH" = "amd64" ]; then NODE_ARCH="x64"; else NODE_ARCH="arm64"; fi && \
    wget -q https://nodejs.org/dist/v20.11.0/node-v20.11.0-linux-${NODE_ARCH}.tar.xz && \
    tar -xf node-v20.11.0-linux-${NODE_ARCH}.tar.xz && \
    mv node-v20.11.0-linux-${NODE_ARCH} /usr/local/node && \
    rm node-v20.11.0-linux-${NODE_ARCH}.tar.xz
ENV PATH="/usr/local/node/bin:${PATH}"

# Python 3.11 + pip
RUN apt-get update && apt-get install -y \
    python3.11 python3-pip python3.11-venv \
    && ln -sf /usr/bin/python3.11 /usr/bin/python \
    && rm -rf /var/lib/apt/lists/*

# Go - use Ubuntu package
RUN apt-get update && apt-get install -y golang-go \
    && rm -rf /var/lib/apt/lists/*

# Rust - use Ubuntu package
RUN apt-get update && apt-get install -y rustc cargo \
    && rm -rf /var/lib/apt/lists/*

# Ruby
RUN apt-get update && apt-get install -y ruby-full \
    && rm -rf /var/lib/apt/lists/*

# yq for YAML parsing - architecture aware
RUN ARCH=$(dpkg --print-architecture) && \
    wget -q https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${ARCH} -O /usr/local/bin/yq && \
    chmod +x /usr/local/bin/yq

# Claude Code CLI
RUN npm install -g @anthropic-ai/claude-code

# Create non-root user (Claude refuses to run --dangerously-skip-permissions as root)
# Give sudo access for extension installation in entrypoint
RUN apt-get update && apt-get install -y sudo && \
    rm -rf /var/lib/apt/lists/* && \
    useradd -m -s /bin/bash claude && \
    echo "claude ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers && \
    mkdir -p /home/claude/.claude && \
    chown -R claude:claude /home/claude

WORKDIR /workspace

# Entrypoint
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Switch to non-root user
USER claude

ENTRYPOINT ["/entrypoint.sh"]
