#!/bin/bash

export VAULT_ADDR='http://vault:8200'
export VAULT_TOKEN='root'

echo "Fetching Fluent Bit server certificate..."

# Wait for PKI
echo "Waiting for PKI to be initialized..."
for i in {1..30}; do
  if vault read pki_int/cert/ca > /dev/null 2>&1; then
    echo "PKI is ready!"
    break
  fi
  echo "  Still waiting for PKI... (attempt $i/30)"
  sleep 2
done

# Fetch certificate
vault write -format=json pki_int/issue/fluent-bit-server \
    common_name="fluent-bit-server" \
    ttl="720h" > /tmp/fluent-certs.json

if [ $? -ne 0 ]; then
    echo "ERROR: Failed to get certificate from Vault"
    cat /tmp/fluent-certs.json
    exit 1
fi

# Extract certificate and key
jq -r '.data.certificate' /tmp/fluent-certs.json > /fluent-bit/certs/cert.pem
jq -r '.data.private_key' /tmp/fluent-certs.json > /fluent-bit/certs/key.pem

# Get CA chain from Vault (has intermediate)
jq -r '.data.ca_chain[]' /tmp/fluent-certs.json > /fluent-bit/certs/ca.pem

# ALSO fetch root CA separately and append it
vault read -field=certificate pki_root/cert/ca >> /fluent-bit/certs/ca.pem

chmod 600 /fluent-bit/certs/*.pem

echo "Certificates updated successfully!"
echo "Certificates in CA file:"
grep -c "BEGIN CERTIFICATE" /fluent-bit/certs/ca.pem