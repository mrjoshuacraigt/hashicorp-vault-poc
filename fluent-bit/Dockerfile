FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# Install everything we need
RUN apt-get update && \
    apt-get install -y \
    bash \
    curl \
    wget \
    jq \
    unzip \
    netcat-openbsd \
    openssl \
    ca-certificates && \
    rm -rf /var/lib/apt/lists/*

# Install Vault CLI
RUN wget -q https://releases.hashicorp.com/vault/1.15.0/vault_1.15.0_linux_amd64.zip && \
    unzip vault_1.15.0_linux_amd64.zip && \
    mv vault /usr/local/bin/ && \
    chmod +x /usr/local/bin/vault && \
    rm vault_1.15.0_linux_amd64.zip

# Verify Vault
RUN vault version

WORKDIR /fluent-bit

CMD ["bash"]