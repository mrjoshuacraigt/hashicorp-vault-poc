auto_auth {
  method {
    type = "approle"
    config = {
      role_id_file_path = "/fluent-bit/certs/role-id"
      secret_id_file_path = "/fluent-bit/certs/secret-id"
      remove_secret_id_file_after_reading = false
    }
  }
}

vault {
  address = "http://vault:8200"
}

# Template for server certificate
template {
  contents = <<-EOT
  {{- with secret "pki_int/issue/fluent-bit-server" "common_name=fluent-bit-server" "ttl=720h" }}
  {{ .Data.certificate }}
  {{- end }}
  EOT
  destination = "/fluent-bit/certs/cert.pem"
  perms = "0600"
}

# Template for private key
template {
  contents = <<-EOT
  {{- with secret "pki_int/issue/fluent-bit-server" "common_name=fluent-bit-server" "ttl=720h" }}
  {{ .Data.private_key }}
  {{- end }}
  EOT
  destination = "/fluent-bit/certs/key.pem"
  perms = "0600"
}

# Template for CA chain (intermediate only - we'll add root separately)
template {
  contents = <<-EOT
  {{- with secret "pki_int/issue/fluent-bit-server" "common_name=fluent-bit-server" "ttl=720h" }}
  {{ .Data.ca_chain | join "\n" }}
  {{- end }}
  EOT
  destination = "/fluent-bit/certs/ca-chain.pem"
  perms = "0600"
  command = "bash -c 'cat /fluent-bit/certs/ca-chain.pem /fluent-bit/certs/root-ca.pem > /fluent-bit/certs/ca.pem && pkill -HUP openssl || true'"
}