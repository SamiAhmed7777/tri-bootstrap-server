#!/usr/bin/env bash
# auto-bootstrap-cron.sh
# =============================================================================
# Generates a fresh TRI bootstrap from a running node's chain data.
# Publishes to local webroot + optional Dropbox.
# Designed to run via cron every 3 days.
#
# SETUP:
#   1. Edit the CONFIG section below
#   2. chmod +x auto-bootstrap-cron.sh
#   3. Test: ./auto-bootstrap-cron.sh
#   4. Add cron (every 3 days at 4 AM):
#      0 4 */3 * * /usr/local/bin/auto-bootstrap-cron.sh >> /var/log/tri-auto-bootstrap.log 2>&1
#
# WHAT IT DOES:
#   1. Checks daemon is running with connections
#   2. Hot-copies chain data into a tarball (no daemon stop)
#   3. Updates stable symlinks so download URLs don't change
#   4. Optionally uploads to Dropbox
#   5. Cleans old local tarballs (keeps last N)
# =============================================================================

set -euo pipefail

# ═══════════════════════════════════════════════════════════════════════
# CONFIG — edit these values for your setup
# ═══════════════════════════════════════════════════════════════════════

# Where tarballs are served from (Caddy/Apache/nginx webroot)
BOOTSTRAP_DIR="/var/www/triangles-bootstrap"

# TRI node data directory
TRI_DATA="/root/.triangles"

# Path to trianglesd RPC binary
TRI_DAEMON="/usr/local/bin/trianglesd"

# Dropbox upload path (empty string to skip Dropbox)
DROPBOX_PATH="/TRI bootstrap/triangles-bootstrap.tar.gz"

# How many old tarballs to keep locally
KEEP_LOCAL=3

# ═══════════════════════════════════════════════════════════════════════
# END CONFIG — don't edit below unless you know what you're doing
# ═══════════════════════════════════════════════════════════════════════

DATE=$(date +%Y-%m-%d)
LOG_PREFIX="[$(date '+%Y-%m-%d %H:%M:%S')]"

echo "$LOG_PREFIX Starting TRI auto-bootstrap"

# Check daemon is running
if ! $TRI_DAEMON getblockchaininfo >/dev/null 2>&1; then
    echo "$LOG_PREFIX ERROR: trianglesd not responding, aborting"
    exit 1
fi

BLOCKS=$($TRI_DAEMON getblockchaininfo 2>/dev/null | jq -r '.blocks')
CONNS=$($TRI_DAEMON getblockchaininfo 2>/dev/null | jq -r '.connections')
HASH=$($TRI_DAEMON getblockchaininfo 2>/dev/null | jq -r '.bestblockhash')

echo "$LOG_PREFIX Current state: blocks=$BLOCKS connections=$CONNS hash=$HASH"

if [ "$CONNS" -lt 1 ]; then
    echo "$LOG_PREFIX WARNING: No connections — bootstrap may be from isolated chain"
fi

# Create tarball (hot copy — does NOT stop daemon)
TARBALL="$BOOTSTRAP_DIR/tri-bootstrap-${DATE}.tar.gz"
echo "$LOG_PREFIX Creating tarball: $TARBALL"

mkdir -p "$BOOTSTRAP_DIR"
cd "$TRI_DATA"
tar czf "$TARBALL" blk0001.dat txleveldb/

SIZE=$(ls -lh "$TARBALL" | awk '{print $5}')
echo "$LOG_PREFIX Tarball created: $SIZE"

# Update stable symlinks — seeds download these fixed URLs
ln -sf "tri-bootstrap-${DATE}.tar.gz" "$BOOTSTRAP_DIR/triangles-bootstrap.tar.gz"
ln -sf "tri-bootstrap-${DATE}.tar.gz" "$BOOTSTRAP_DIR/tri-bootstrap.tar.gz"
echo "$LOG_PREFIX Symlinks updated"

# Optional Dropbox upload
if [ -n "$DROPBOX_PATH" ] && command -v dbxcli &>/dev/null; then
    echo "$LOG_PREFIX Uploading to Dropbox..."
    dbxcli put "$TARBALL" "$DROPBOX_PATH" 2>&1 || {
        echo "$LOG_PREFIX WARNING: Dropbox upload failed"
    }
fi

# Clean old tarballs
cd "$BOOTSTRAP_DIR"
ls -t tri-bootstrap-*.tar.gz 2>/dev/null | tail -n +$((KEEP_LOCAL + 1)) | xargs -r rm -f
echo "$LOG_PREFIX Cleaned old tarballs (keeping last $KEEP_LOCAL)"

echo "$LOG_PREFIX Done. blocks=$BLOCKS hash=$HASH size=$SIZE"
