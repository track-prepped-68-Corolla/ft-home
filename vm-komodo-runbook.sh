#!/usr/bin/env bash
# vm-komodo runbook helper — the hands-on steps of containers/komodo-gitops-setup.md.
#
# Run on strix from the ft-home checkout. One step per invocation, in order:
#
#   ./vm-komodo-runbook.sh resize      # grow docker.img to 60 GiB (stops/starts the VM)
#   ./vm-komodo-runbook.sh tailscale   # one-time manual tailnet join of the guest
#   ./vm-komodo-runbook.sh recipient   # guest PQ age recipient -> .sops.yaml
#   ./vm-komodo-runbook.sh secrets     # write + encrypt var/secrets/shared/komodo.yaml
#   ./vm-komodo-runbook.sh verify      # check secrets keys, Komodo and Caddy
#   ./vm-komodo-runbook.sh komodo-env  # Komodo's own creds into komodo.yaml (ft.komodo.sopsEnv)
#
# Before `recipient`: ft.vmSecrets.enable (guest) + shareSecrets (host), `ft switch`.
# After `secrets`:    fill media.env VPN blanks, ft.komodo.secrets.periphery.enable,
#                     commit, `ft switch`, then `verify`.
set -euo pipefail

VM=vm-komodo
TAILNET_NAME=home   # the guest's tailnet hostname (vms/vm-komodo --hostname)
GUEST=10.0.100.2
IMG_DIR=/var/lib/microvm/$VM
REPO=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "run inside the ft-home checkout" >&2; exit 1; }
SECRETS_DIR=$REPO/var/secrets
SOPS_CFG=$SECRETS_DIR/.sops.yaml

say() { printf '\n:: %s\n' "$*"; }
die() { printf ':: error: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null || die "missing '$1' (try: nix shell nixpkgs#$2)"; }

cmd_resize() {
  local img=$IMG_DIR/docker.img
  sudo test -f "$img" || die "$img not found — has the VM booted once?"
  local size
  size=$(sudo stat -c %s "$img")
  if (( size >= 60 * 1024 ** 3 )); then say "docker.img is already >= 60 GiB"; return; fi
  say "Stopping microvm@$VM and growing $img to 60 GiB"
  sudo systemctl stop "microvm@$VM"
  sudo truncate -s 60G "$img"
  sudo e2fsck -fy "$img" || [ $? -le 1 ]   # exit 1 = errors corrected, fine
  sudo resize2fs "$img"
  sudo systemctl start "microvm@$VM"
  say "Done. Guest restarting."
}

cmd_tailscale() {
  say "Joining $VM to the tailnet (follow the login URL it prints)"
  ssh "root@$GUEST" tailscale up
  ssh "root@$GUEST" tailscale status | head -5
}

cmd_recipient() {
  # ft.vmSecrets generates a post-quantum (ML-KEM-768 + X25519) age identity on
  # the guest's persistent sshkeys volume and publishes its recipient next to
  # it. The SSH host key is no longer a sops recipient.
  local rcpt
  rcpt=$(ssh -o ConnectTimeout=10 "root@$GUEST" cat /var/lib/ssh/age-pq.pub) \
    || die "couldn't read /var/lib/ssh/age-pq.pub — is ft.vmSecrets on (usePQ) and the VM up?"
  [[ $rcpt =~ ^age1pq1[0-9a-z]{100,}$ ]] || die "not a post-quantum age recipient: ${rcpt:0:40}..."
  say "Guest recipient: $rcpt"

  if grep -q '&komodo_guest' "$SOPS_CFG"; then
    say ".sops.yaml already has a komodo_guest key — check it matches, not touching it"
    return
  fi
  cp "$SOPS_CFG" "$SOPS_CFG.bak"
  # Key anchor after `keys:`; komodo.yaml rule FIRST under creation_rules,
  # because sops uses the first matching path_regex. Encrypted to the guest
  # (so it can decrypt) and strix (so you can still edit it with
  # `sudo SOPS_AGE_KEY_FILE=/var/lib/sops-nix/key.txt sops ...`; strix root can
  # read the guest's disk anyway, so this costs no isolation).
  awk -v r="$rcpt" '
    /^keys:/           { print; print "  - &komodo_guest " r "   # vm-komodo guest PQ age key"; next }
    /^creation_rules:/ { print
                         print "  - path_regex: shared/komodo\\.yaml$"
                         print "    key_groups:"
                         print "      - age: [*komodo_guest, *strix]"
                         next }
    { print }' "$SOPS_CFG.bak" > "$SOPS_CFG"
  say "Updated $SOPS_CFG (backup: .sops.yaml.bak):"
  git -C "$REPO" diff -- "$SOPS_CFG"
}

cmd_secrets() {
  need sops sops
  need openssl openssl
  local out=$SECRETS_DIR/shared/komodo.yaml
  [ -e "$out" ] && die "$out exists — edit it with: sops $out"
  grep -q '&komodo_guest' "$SOPS_CFG" || die "run '$0 recipient' first"

  local wg ts
  read -rsp "WireGuard private key: " wg; echo
  read -rsp "Tailscale reusable auth key (tskey-auth-...): " ts; echo
  [ -n "$wg" ] && [ -n "$ts" ] || die "both keys are required"

  local grafana
  grafana=$(openssl rand -base64 18 | tr -d '/+=')
  local plain
  plain=$(mktemp -p /dev/shm komodo.XXXXXX)
  trap 'shred -u "$plain" 2>/dev/null || rm -f "$plain"' EXIT
  chmod 600 "$plain"
  cat > "$plain" <<EOF
komodo:
    periphery_secrets: |
        [secrets]
        WIREGUARD_PRIVATE_KEY        = "$wg"
        ARIA2_RPC_SECRET             = "$(openssl rand -hex 24)"
        HOMARR_SECRET_ENCRYPTION_KEY = "$(openssl rand -hex 32)"
        GRAFANA_ADMIN_PASSWORD       = "$grafana"
        SEARXNG_SECRET               = "$(openssl rand -hex 32)"
        ANYTHINGLLM_JWT_SECRET       = "$(openssl rand -hex 32)"
tailscale:
    authkey: "$ts"
EOF
  # sops picks its config from the cwd upward, and the rule by filename.
  (cd "$SECRETS_DIR" && mkdir -p shared && sops --encrypt --filename-override shared/komodo.yaml "$plain" > shared/komodo.yaml)
  say "Wrote $out (encrypted to the guest + strix)."
  say "Grafana login: admin / $grafana   (save it in KeePassXC)"
}

cmd_verify() {
  local SSH=(ssh -o ConnectTimeout=10 "root@$GUEST")
  say "komodo.yaml top-level keys:"
  grep -oE '^[a-z_]+:|^    [a-z_]+:' "$SECRETS_DIR/shared/komodo.yaml" || echo "  (missing)"
  say "Komodo Core:"
  curl -fsS --max-time 10 -o /dev/null -w '  HTTP %{http_code}\n' "http://$GUEST:9120" || echo "  unreachable"
  say "Caddy via tailnet (http://$TAILNET_NAME/):"
  curl -fsS --max-time 10 -o /dev/null -w '  HTTP %{http_code}\n' "http://$TAILNET_NAME/" || echo "  unreachable"
  # One ssh (one security-key touch) for everything inside the guest; each
  # docker call is capped so a wedged dockerd reports instead of hanging.
  say "Guest: secrets, containers, problems:"
  "${SSH[@]}" '
    ls -l /run/secrets/komodo/periphery_secrets /run/secrets/tailscale/authkey 2>&1 | sed "s/^/  /"
    echo
    if ! timeout 15 docker ps --format "  {{.Names}}\t{{.Status}}"; then
      echo "  docker not answering (wedged dockerd?)"; exit 0
    fi
    bad=$(timeout 15 docker ps -a --format "{{.Names}}|{{.Status}}" | awk -F"|" "\$2 !~ /^Up / || \$2 ~ /unhealthy|health: starting/ { print \$1 \"  \" \$2 }")
    echo
    if [ -n "$bad" ]; then echo "  needs attention:"; echo "$bad" | sed "s/^/    /"; else echo "  all containers up"; fi
  ' || echo "  ssh to $GUEST failed"
}

cmd_komodo_env() {
  need sops sops
  need openssl openssl
  need jq jq
  local f=$SECRETS_DIR/shared/komodo.yaml
  [ -f "$f" ] || die "$f missing — run '$0 secrets' first"

  # The DB password must be what Postgres was initialised with, or Core and
  # FerretDB can't log in. Read it from the creds.env Komodo was first deployed
  # with (still on the guest, unused once sopsEnv is on) — never assume it.
  local dbpw
  dbpw=$(ssh -o ConnectTimeout=10 "root@$GUEST" \
    "sed -n 's/^KOMODO_DATABASE_PASSWORD=//p' /opt/komodo/creds.env" 2>/dev/null | head -1) || true
  if [ -n "$dbpw" ]; then
    say "Using the database password Postgres was initialised with (from the guest's creds.env)."
  else
    # /opt/komodo is on the guest's ephemeral root and isn't re-seeded once
    # sopsEnv is on. vms/vm-komodo never set ft.komodo.dbPassword, so Postgres
    # was initialised with the framework default.
    dbpw=komodo
    say "No creds.env on the guest — using the framework default DB password ('komodo')."
  fi

  # komodo.yaml is encrypted to the guest + strix. strix decrypts with its
  # post-quantum sops identity (ft.sops.usePQ, /var/lib/sops-nix/key.txt).
  # Until komodo.yaml has been re-encrypted to PQ recipients, it still needs
  # the classical identity derived from strix's SSH host key, so that is added
  # to a root-only tmpfs copy only while the file has no age1pq1 recipient.
  local keyf sops_bin
  sops_bin=$(command -v sops)
  sudo test -s /var/lib/sops-nix/key.txt || die "/var/lib/sops-nix/key.txt missing — ft switch with ft.sops.usePQ first"
  keyf=$(sudo mktemp -p /dev/shm sops-age.XXXXXX)
  # shellcheck disable=SC2064
  trap "sudo rm -f '$keyf'" RETURN
  sudo sh -c "cat /var/lib/sops-nix/key.txt > '$keyf'"
  if ! grep -q 'recipient: age1pq1' "$f"; then
    need ssh-to-age ssh-to-age
    say "$f is not yet PQ-encrypted — also using strix's classical SSH-derived identity."
    sudo sh -c "'$(command -v ssh-to-age)' -private-key -i /etc/ssh/ssh_host_ed25519_key >> '$keyf'"
  fi

  local env
  if grep -qE '^    env:' "$f"; then
    # Already there: fix only the DB password line, keep the other secrets.
    env=$(sudo env SOPS_AGE_KEY_FILE="$keyf" "$sops_bin" -d --extract '["komodo"]["env"]' "$f" |
      grep -v '^KOMODO_DATABASE_PASSWORD=')
    env=$(printf 'KOMODO_DATABASE_PASSWORD=%s\n%s\n' "$dbpw" "$env")
    say "komodo.env exists — updating its KOMODO_DATABASE_PASSWORD only."
  else
    # KOMODO_INIT_ADMIN_PASSWORD only applies on a fresh database (change the
    # live admin password in the UI). JWT + webhook secrets rotate freely
    # (rotating JWT just logs browser sessions out; API keys keep working).
    env=$(printf 'KOMODO_DATABASE_PASSWORD=%s\nKOMODO_INIT_ADMIN_PASSWORD=%s\nKOMODO_JWT_SECRET=%s\nKOMODO_WEBHOOK_SECRET=%s\n' \
      "$dbpw" "$(openssl rand -hex 16)" "$(openssl rand -hex 32)" "$(openssl rand -hex 32)")
  fi
  sudo env SOPS_AGE_KEY_FILE="$keyf" "$sops_bin" set "$f" '["komodo"]["env"]' "$(jq -Rs . <<<"$env")"
  sudo chown "$(id -u):$(id -g)" "$f"
  say "Wrote komodo.env in $f. Next: commit + push it, then ft switch (sopsEnv picks it up)."
}

case "${1:-}" in
  resize | tailscale | recipient | secrets | verify) "cmd_$1" ;;
  komodo-env) cmd_komodo_env ;;
  *) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
