#!/bin/bash
set -e

export VAULT_ADDR='http://vault:8200'
export VAULT_TOKEN='root'

echo "=== Vault PKI Bootstrap Container ==="
echo "Waiting for Vault to be ready..."

# Wait for Vault to be healthy
until vault status > /dev/null 2>&1; do
  echo "  Waiting for Vault..."
  sleep 2
done

echo "✅ Vault is ready!"
echo ""
echo "=== Initializing Vault PKI ==="

# Enable PKI secrets engines
echo "Enabling PKI engines..."
vault secrets enable -path=pki_root pki 2>/dev/null || echo "  pki_root already enabled"
vault secrets enable -path=pki_int pki 2>/dev/null || echo "  pki_int already enabled"

# Configure max lease TTL
vault secrets tune -max-lease-ttl=87600h pki_root
vault secrets tune -max-lease-ttl=43800h pki_int

echo ""
echo "=== Creating Root CA ==="
vault write -format=json pki_root/root/generate/internal \
    common_name="POC Root CA" \
    issuer_name="root-2025" \
    ttl=87600h | jq -r '.data.certificate' > /tmp/root_ca.pem

echo "✅ Root CA created!"

vault write pki_root/config/urls \
    issuing_certificates="http://vault:8200/v1/pki_root/ca" \
    crl_distribution_points="http://vault:8200/v1/pki_root/crl"

echo ""
echo "=== Creating Intermediate CA ==="

# Step 1: Generate intermediate CSR (creates private key internally)
vault write -format=json pki_int/intermediate/generate/internal \
    common_name="POC Intermediate CA" \
    | jq -r '.data.csr' > /tmp/pki_intermediate.csr

echo "Intermediate CSR generated"

# Step 2: Sign with root CA - get JUST the certificate (not bundle)
vault write -format=json pki_root/root/sign-intermediate \
    issuer_ref="root-2025" \
    csr=@/tmp/pki_intermediate.csr \
    format=pem \
    ttl=43800h | jq -r '.data.certificate' > /tmp/intermediate.cert.pem

echo "Intermediate CSR signed by root CA"

# Step 3: Import the signed certificate
vault write pki_int/intermediate/set-signed \
    certificate=@/tmp/intermediate.cert.pem

echo "✅ Intermediate CA imported!"

# Verify we have both issuer and key
echo ""
echo "Verifying intermediate CA setup..."
ISSUERS=$(vault list -format=json pki_int/issuers | jq -r 'length')
KEYS=$(vault list -format=json pki_int/keys | jq -r 'length')
echo "Issuers: $ISSUERS (should be 1)"
echo "Keys: $KEYS (should be 1)"

if [ "$KEYS" != "1" ]; then
    echo "ERROR: No key found for intermediate CA!"
    exit 1
fi

# Get the actual issuer ID
echo ""
echo "Getting issuer ID..."
DEFAULT_ISSUER=$(vault list -format=json pki_int/issuers | jq -r '.[0]')
echo "Using issuer ID: $DEFAULT_ISSUER"

vault write pki_int/config/urls \
    issuing_certificates="http://vault:8200/v1/pki_int/ca" \
    crl_distribution_points="http://vault:8200/v1/pki_int/crl"

echo ""
echo "=== Creating Roles ==="
vault write pki_int/roles/rsyslog-client \
    issuer_ref="$DEFAULT_ISSUER" \
    allowed_domains="rsyslog-client" \
    allow_bare_domains=true \
    max_ttl="720h" \
    key_usage="DigitalSignature,KeyEncipherment" \
    ext_key_usage="ClientAuth"

echo "✅ Created rsyslog-client role"

vault write pki_int/roles/fluent-bit-server \
    issuer_ref="$DEFAULT_ISSUER" \
    allowed_domains="fluent-bit-server" \
    allow_bare_domains=true \
    max_ttl="720h" \
    key_usage="DigitalSignature,KeyEncipherment" \
    ext_key_usage="ServerAuth"

echo "✅ Created fluent-bit-server role"

echo ""
echo "=== Setting up AppRole for rsyslog ==="
vault auth enable approle 2>/dev/null || echo "  approle already enabled"

vault policy write rsyslog-policy - <<EOF
path "pki_int/issue/rsyslog-client" {
  capabilities = ["create", "update"]
}
EOF

vault write auth/approle/role/rsyslog-role \
    token_policies="rsyslog-policy" \
    token_ttl=1h \
    token_max_ttl=4h

echo "✅ AppRole configured"

echo ""
echo "=== Setting up AppRole for fluent-bit ==="

vault policy write fluent-bit-policy - <<EOF
path "pki_int/issue/fluent-bit-server" {
  capabilities = ["create", "update"]
}
EOF

vault write auth/approle/role/fluent-bit-role \
    token_policies="fluent-bit-policy" \
    token_ttl=1h \
    token_max_ttl=4h

echo "✅ AppRole configured for fluent-bit"

echo ""
echo "=== Testing Certificate Issuance ==="
vault write pki_int/issue/fluent-bit-server \
    common_name="fluent-bit-server" \
    ttl="1h" > /dev/null

if [ $? -eq 0 ]; then
    echo "✅ Test certificate issued successfully!"
else
    echo "❌ Failed to issue test certificate!"
    exit 1
fi

echo ""
echo "=========================================="
echo "✅ Vault PKI Setup Complete!"
echo "=========================================="
echo "Root CA: POC Root CA"
echo "Intermediate CA: POC Intermediate CA"
echo "Roles: rsyslog-client, fluent-bit-server"
echo "AppRole: Configured for rsyslog"
echo "=========================================="
echo ""
echo "Applications can now request certificates!"