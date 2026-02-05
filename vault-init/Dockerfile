FROM hashicorp/vault:latest

# Install tools needed for initialization
RUN apk add --no-cache jq bash curl

# Copy initialization script
COPY init-pki.sh /scripts/init-pki.sh
RUN chmod +x /scripts/init-pki.sh

# Set working directory
WORKDIR /scripts

# Run initialization script by default
CMD ["/scripts/init-pki.sh"]