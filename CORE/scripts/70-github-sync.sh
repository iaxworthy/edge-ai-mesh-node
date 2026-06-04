#!/usr/bin/env bash
# CORE/scripts/70-github-sync.sh
# Wire the node to a GitHub repo: clone the project, auto-pull on a timer, and
# (optionally) push collected learnings. This is the foundation that PROJECT-02
# (desktop hub) builds on for remote control.
source "$(dirname "$0")/lib/common.sh"
require_root

REPO="$(cfg github.repo "")"
BRANCH="$(cfg github.branch main)"
WORKDIR="$(cfg github.workdir "$EDGE_OPT/repo")"
INTERVAL="$(cfg github.pull_interval_minutes 15)"

[ -n "$REPO" ] || { warn "github.repo not set in node.yaml; skipping."; exit 0; }

step "Ensuring git identity for the node"
sudo -u "$EDGE_USER" git config --global user.name  "$(cfg node.id node)" || true
sudo -u "$EDGE_USER" git config --global user.email "$(cfg node.id node)@edge.local" || true

step "Clone or update $REPO"
if [ -d "$WORKDIR/.git" ]; then
  sudo -u "$EDGE_USER" git -C "$WORKDIR" pull --ff-only origin "$BRANCH" || warn "pull failed"
else
  sudo -u "$EDGE_USER" git clone --branch "$BRANCH" "$REPO" "$WORKDIR" \
    || die "Clone failed. For SSH remotes, add this node's key as a deploy key:
            sudo -u $EDGE_USER ssh-keygen -t ed25519 -C '$(cfg node.id node)'
            cat /home/$EDGE_USER/.ssh/id_ed25519.pub   # add to GitHub repo > Deploy keys"
fi

# Deploy a sync helper that both pull and push logic can share.
step "Installing sync helper + systemd timer"
cat >"$EDGE_OPT/git-sync.sh" <<EOF
#!/usr/bin/env bash
set -e
cd "$WORKDIR"
git pull --ff-only origin "$BRANCH" || true
if [ "$(cfg github.push_learnings false)" = "true" ]; then
  mkdir -p "$WORKDIR/learnings/$(cfg node.id node)"
  cp -f "$EDGE_OPT/state/"*.json "$WORKDIR/learnings/$(cfg node.id node)/" 2>/dev/null || true
  if [ -n "\$(git status --porcelain)" ]; then
    git add -A
    git commit -m "node $(cfg node.id node): sync \$(date -u +%FT%TZ)" || true
    git push origin "$BRANCH" || true
  fi
fi
EOF
chmod +x "$EDGE_OPT/git-sync.sh"
chown "$EDGE_USER":"$EDGE_USER" "$EDGE_OPT/git-sync.sh"

if [ "$INTERVAL" -gt 0 ] 2>/dev/null; then
  cat >/etc/systemd/system/edge-git-sync.service <<EOF
[Unit]
Description=Edge AI git sync (pull project, push learnings)
[Service]
Type=oneshot
User=$EDGE_USER
ExecStart=$EDGE_OPT/git-sync.sh
EOF
  cat >/etc/systemd/system/edge-git-sync.timer <<EOF
[Unit]
Description=Run edge-git-sync every ${INTERVAL} min
[Timer]
OnBootSec=2min
OnUnitActiveSec=${INTERVAL}min
[Install]
WantedBy=timers.target
EOF
  systemctl daemon-reload
  systemctl enable --now edge-git-sync.timer
  ok "Auto-sync every ${INTERVAL} min enabled."
else
  ok "Manual sync only. Run: $EDGE_OPT/git-sync.sh"
fi
