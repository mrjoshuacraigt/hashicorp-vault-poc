# Vault PKI for Automated Certificate Management
## Google Slides Outline

---

## SLIDE 1: Title Slide

**Title:** Vault PKI for Automated Certificate Management
**Subtitle:** Proof of Concept: Securing Log Transport with mTLS
**Author:** Josh Taylor
**Date:** February 2026

---

## SLIDE 2: The Problem

**Title:** Why Are We Here?

- Manual certificate management doesn't scale
  - Teams track expiry dates in spreadsheets or calendars
  - Renewal is a manual, error-prone process
  - One missed renewal = service outage
- Long-lived certificates increase blast radius
  - Compromised certs remain valid for months or years
  - No easy way to rotate quickly across services
- No centralized visibility
  - Who issued what? When does it expire? Who has access?
  - Auditing is painful or nonexistent

**Speaker notes:** Frame this around real incidents if possible — expired certs causing outages (e.g., the Microsoft Teams outage in 2020, Equifax in 2017). This is a solved problem; we just need to adopt the tooling.

---

## SLIDE 3: What If Certificates Were Disposable?

**Title:** The Short-Lived Certificate Model

- Instead of 1-2 year certs, issue certs that live for hours or days
- If a cert is compromised, it expires before it can be exploited
- No need for complex revocation infrastructure (CRL/OCSP)
- Services request fresh certs automatically — no human in the loop

**Speaker notes:** This is the mental shift. Stop treating certs as precious artifacts and start treating them as ephemeral tokens. This is the same model used by service meshes like Istio and Consul Connect.

---

## SLIDE 4: Proposed Solution — HashiCorp Vault PKI

**Title:** Vault as Your Internal Certificate Authority

- Vault's PKI secrets engine acts as a fully programmable CA
- API-driven: services request certs programmatically
- Role-based access: each service gets only the certs it's allowed to request
- Built-in TTL enforcement: certs are short-lived by design
- Audit logging: every issuance is tracked

**Key components:**
| Component | Purpose |
|-----------|---------|
| PKI Secrets Engine | Issues and manages X.509 certificates |
| AppRole Auth | Machine-to-machine authentication |
| Vault Agent | Sidecar that auto-renews certs |
| Policies | Scoped access per service |

---

## SLIDE 5: Architecture Overview

**Title:** POC Architecture

**Diagram:** Use `diagrams/architecture.mmd` — render at https://mermaid.live and export as PNG/SVG

- Vault runs as the central CA
- Root CA signs the Intermediate CA (root can be taken offline in production)
- Intermediate CA issues leaf certs to services
- rsyslog authenticates with a client certificate
- Fluent Bit presents a server certificate
- Both verify each other via the shared CA chain (mTLS)

---

## SLIDE 6: Trust Chain Deep Dive

**Title:** The Certificate Chain of Trust

**Three-tier hierarchy:**

1. **Root CA** ("POC Root CA")
   - Self-signed, max TTL: 10 years
   - Signs only the intermediate — never issues leaf certs directly
   - In production: stored offline or in an HSM

2. **Intermediate CA** ("POC Intermediate CA")
   - Signed by root, max TTL: 5 years
   - This is the active issuer for all service certificates
   - Can be rotated without replacing the root

3. **Leaf Certificates** (per-service)
   - Short-lived: 720h (30 days) in POC, could be hours in production
   - Scoped by role: `rsyslog-client` (ClientAuth) vs `fluent-bit-server` (ServerAuth)
   - Automatically renewed before expiry

**Speaker notes:** The key insight is separation of concerns. Root CA is your crown jewel — it rarely changes. Intermediate does the day-to-day work. If it's compromised, you revoke it and issue a new one without touching the root.

---

## SLIDE 7: How Services Authenticate to Vault

**Title:** AppRole Authentication

**The problem:** Services need certs, but how do they prove who they are to Vault?

**AppRole flow:**
1. Vault admin creates a role (e.g., `rsyslog-role`) with a policy
2. The role gets a **Role ID** (like a username — stable, not secret)
3. Vault generates a **Secret ID** (like a password — single-use or time-limited)
4. The service presents both to get a short-lived Vault token
5. The token is scoped to only `pki_int/issue/rsyslog-client`

**Policy example (from the POC):**
```hcl
path "pki_int/issue/rsyslog-client" {
  capabilities = ["create", "update"]
}
```

**Speaker notes:** This is least-privilege in action. rsyslog can only issue client certs for itself. It can't read other secrets, issue server certs, or do anything else in Vault.

---

## SLIDE 8: Certificate Lifecycle

**Title:** From Issuance to Renewal — Fully Automated

**Step 1: Bootstrap (init-pki.sh)**
- Enable PKI engines (root + intermediate)
- Generate root CA, sign intermediate
- Create roles with scoped permissions
- Configure AppRole auth + policies

**Step 2: Certificate Issuance**
- Service authenticates via AppRole
- Requests cert: `vault write pki_int/issue/fluent-bit-server common_name="fluent-bit-server" ttl="720h"`
- Receives: certificate, private key, CA chain
- All via API — no files to copy, no tickets to file

**Step 3: Automatic Renewal (Vault Agent)**
- Vault Agent runs as a sidecar
- Monitors cert TTL, re-issues before expiry
- Writes new cert/key to disk
- Triggers service reload (e.g., `pkill -HUP`)

---

## SLIDE 9: The POC in Action

**Title:** Live Demo

**Single command to stand up the entire environment:**
```bash
docker compose up --build
```

**What happens:**
1. Vault starts in dev mode
2. `vault-init` bootstraps the entire PKI hierarchy (root CA, intermediate CA, roles, AppRole)
3. `fluent-bit-server` requests a server cert from Vault, starts TLS listener on port 6514
4. `rsyslog-client` requests a client cert from Vault, connects to Fluent Bit over mTLS

**What to show:**
- Certificates being issued in the logs
- `openssl x509` output showing short TTLs, correct CN, issuer chain
- mTLS connection established between rsyslog and Fluent Bit
- Vault UI at http://localhost:8200 (token: `root`) — show issued certs, roles, policies

---

## SLIDE 10: What We Proved

**Title:** POC Findings

| Finding | Detail |
|---------|--------|
| Automated PKI bootstrap | Full CA hierarchy stood up in ~10 seconds |
| API-driven cert issuance | No manual CSR/signing workflow needed |
| Short-lived certs | 720h TTL enforced by role, could go as low as minutes |
| Scoped access | Each service can only issue its own cert type |
| mTLS works end-to-end | rsyslog client cert verified by Fluent Bit server |
| Vault Agent renewal | Template-based auto-renewal with service reload |
| Reproducible | Entire environment is `docker compose up` |

---

## SLIDE 11: Production Considerations

**Title:** What Changes for Production

| POC | Production |
|-----|-----------|
| Dev mode Vault (in-memory) | HA Vault cluster with Raft/Consul storage |
| Hardcoded root token | Auto-unseal via AWS KMS / Azure Key Vault / GCP CKMS |
| Root CA generated inline | Root CA generated offline, stored in HSM |
| 720h leaf cert TTL | 24-72h TTL depending on risk tolerance |
| AppRole with static credentials | AppRole with wrapped Secret IDs or platform auth (AWS/K8s) |
| No revocation | CRL/OCSP configured, or rely on short TTLs |
| No monitoring | Alert on cert expiry, failed renewals, Vault health |
| Single network | Network segmentation, Vault behind firewall |

---

## SLIDE 12: Comparison With Alternatives

**Title:** Why Vault Over Other Approaches?

| Approach | Pros | Cons |
|----------|------|------|
| **Manual / Let's Encrypt** | Simple, free | Doesn't work for internal services, no mTLS |
| **AWS ACM Private CA** | Managed, integrates with AWS | $400/mo per CA, AWS-only |
| **cert-manager (K8s)** | Great for Kubernetes | K8s-only, doesn't cover VMs/bare metal |
| **Vault PKI** | Multi-platform, API-driven, audit trail, integrates with everything | Requires operating Vault (or HCP Vault) |
| **SPIFFE/SPIRE** | Identity-first, service mesh native | Higher complexity, narrower use case |

**Speaker notes:** Vault wins when you need a single PKI solution across Kubernetes, VMs, and cloud services. If you're 100% on K8s, cert-manager + Vault issuer is a strong combo.

---

## SLIDE 13: Recommended Next Steps

**Title:** Where Do We Go From Here?

**Phase 1: Foundation**
- Deploy Vault cluster (or adopt HCP Vault)
- Generate production root CA offline
- Establish intermediate CA rotation policy

**Phase 2: Pilot**
- Pick one service pair (e.g., log forwarding) to migrate to Vault-issued certs
- Integrate Vault Agent sidecar into deployment pipeline
- Set up monitoring and alerting on cert renewals

**Phase 3: Expand**
- Roll out to additional services
- Integrate with Kubernetes via cert-manager Vault issuer
- Enable audit logging and compliance reporting
- Evaluate cross-datacenter PKI topology

---

## SLIDE 14: Q&A

**Title:** Questions?

**Resources:**
- POC Repository: [link to your repo]
- Vault PKI Docs: https://developer.hashicorp.com/vault/docs/secrets/pki
- Vault Agent Docs: https://developer.hashicorp.com/vault/docs/agent-and-proxy/agent

**To try it yourself:**
```bash
git clone <repo-url>
docker compose up --build
# Open http://localhost:8200 (token: root)
```