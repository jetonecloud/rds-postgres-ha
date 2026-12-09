#!/usr/bin/env bash
# Restore drill: prove the backups restore, and time how long it takes.
#
# Restores a point-in-time copy of an RDS PostgreSQL instance next to it
# (same subnet group, security groups and parameter group, Single-AZ, its
# own managed password), waits until it is available, prints how long that
# took, and deletes it again unless --keep is given.
#
# The minutes it prints are your restore time. Put them in your runbook.
#
# Needs: aws CLI v2 with credentials allowed to describe, restore and
# delete RDS instances. It never touches the source instance.
#
# Usage:
#   scripts/restore-drill.sh --source prod-app [--time 2026-12-01T10:00:00Z]
#                            [--instance-class db.t4g.medium] [--keep]
#                            [--region us-east-1] [--dry-run]

set -euo pipefail

SOURCE=""
RESTORE_TIME=""
INSTANCE_CLASS=""
KEEP=false
DRY_RUN=false
REGION_ARGS=()
DRILL_TAG="restore-drill"

usage() {
  sed -n '2,/^$/{s/^# \{0,1\}//;p}' "$0"
  exit "${1:-0}"
}

log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
die() { log "error: $*"; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --source) SOURCE="${2:?--source needs a value}"; shift 2 ;;
    --time) RESTORE_TIME="${2:?--time needs a value}"; shift 2 ;;
    --instance-class) INSTANCE_CLASS="${2:?--instance-class needs a value}"; shift 2 ;;
    --region) REGION_ARGS=(--region "${2:?--region needs a value}"); shift 2 ;;
    --keep) KEEP=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    -h | --help) usage 0 ;;
    *) log "unknown argument: $1"; usage 2 ;;
  esac
done

[[ -n "$SOURCE" ]] || { log "--source is required"; usage 2; }
command -v aws >/dev/null 2>&1 || die "aws CLI not found"

rds() { aws rds "${REGION_ARGS[@]}" "$@"; }

# Run a mutating command, or only print it with --dry-run.
run() {
  if $DRY_RUN; then
    printf 'dry-run:' >&2
    printf ' %q' "$@" >&2
    printf '\n' >&2
  else
    "$@"
  fi
}

# RDS identifiers are at most 63 characters and may not end in a hyphen.
SUFFIX="-drill-$(date -u +%m%d%H%M)"
TARGET="${SOURCE:0:$((63 - ${#SUFFIX}))}"
TARGET="${TARGET%-}${SUFFIX}"

log "reading $SOURCE"
read -r SUBNET_GROUP PARAM_GROUP SOURCE_CLASS KMS_KEY LATEST < <(
  rds describe-db-instances --db-instance-identifier "$SOURCE" \
    --query 'DBInstances[0].[DBSubnetGroup.DBSubnetGroupName, DBParameterGroups[0].DBParameterGroupName, DBInstanceClass, KmsKeyId, LatestRestorableTime]' \
    --output text
)
mapfile -t SECURITY_GROUPS < <(
  rds describe-db-instances --db-instance-identifier "$SOURCE" \
    --query 'DBInstances[0].VpcSecurityGroups[].VpcSecurityGroupId' --output text | tr '\t' '\n'
)

[[ "$LATEST" != "None" ]] || die "$SOURCE has no restorable time. Are automated backups on?"
INSTANCE_CLASS="${INSTANCE_CLASS:-$SOURCE_CLASS}"

restore_point=(--use-latest-restorable-time)
if [[ -n "$RESTORE_TIME" ]]; then
  restore_point=(--restore-time "$RESTORE_TIME")
fi

log "restoring $SOURCE to $TARGET (${RESTORE_TIME:-latest restorable time, $LATEST}) as $INSTANCE_CLASS"
START=$(date +%s)

run aws rds "${REGION_ARGS[@]}" restore-db-instance-to-point-in-time \
  --source-db-instance-identifier "$SOURCE" \
  --target-db-instance-identifier "$TARGET" \
  "${restore_point[@]}" \
  --db-instance-class "$INSTANCE_CLASS" \
  --db-subnet-group-name "$SUBNET_GROUP" \
  --vpc-security-group-ids "${SECURITY_GROUPS[@]}" \
  --db-parameter-group-name "$PARAM_GROUP" \
  --no-multi-az \
  --no-publicly-accessible \
  --no-deletion-protection \
  --manage-master-user-password \
  --master-user-secret-kms-key-id "$KMS_KEY" \
  --tags "Key=Purpose,Value=$DRILL_TAG" "Key=DrillSource,Value=$SOURCE" \
  --output text --query 'DBInstance.DBInstanceIdentifier' >/dev/null

if $DRY_RUN; then
  log "dry run: nothing restored"
  exit 0
fi

cleanup_hint() {
  log "the drill instance $TARGET is still there. Delete it with:"
  log "  aws rds ${REGION_ARGS[*]} delete-db-instance --db-instance-identifier $TARGET --skip-final-snapshot --delete-automated-backups"
}
trap cleanup_hint INT TERM

# `aws rds wait` gives up after 30 minutes; a large restore takes longer.
log "waiting for $TARGET to become available (this usually takes 10-30 minutes)"
until rds wait db-instance-available --db-instance-identifier "$TARGET" 2>/dev/null; do
  status=$(rds describe-db-instances --db-instance-identifier "$TARGET" \
    --query 'DBInstances[0].DBInstanceStatus' --output text 2>/dev/null || echo unknown)
  case "$status" in
    failed | incompatible-restore | incompatible-parameters | incompatible-network)
      cleanup_hint
      die "restore ended in status '$status'"
      ;;
  esac
  log "still $status"
done
trap - INT TERM

ELAPSED=$(( ($(date +%s) - START) / 60 ))
ENDPOINT=$(rds describe-db-instances --db-instance-identifier "$TARGET" \
  --query 'DBInstances[0].Endpoint.Address' --output text)

log "restored in ${ELAPSED} minutes: $ENDPOINT"
log "connect from inside the VPC and check your data, e.g. the newest row of a busy table"

if $KEEP; then
  cleanup_hint
  exit 0
fi

# Refuse to delete anything this script did not create.
purpose=$(rds list-tags-for-resource \
  --resource-name "$(rds describe-db-instances --db-instance-identifier "$TARGET" --query 'DBInstances[0].DBInstanceArn' --output text)" \
  --query "TagList[?Key=='Purpose'].Value | [0]" --output text)
[[ "$purpose" == "$DRILL_TAG" ]] || die "$TARGET is not tagged Purpose=$DRILL_TAG; not deleting it"

log "deleting $TARGET"
rds delete-db-instance --db-instance-identifier "$TARGET" \
  --skip-final-snapshot --delete-automated-backups \
  --output text --query 'DBInstance.DBInstanceStatus' >/dev/null
log "done. Restore time: ${ELAPSED} minutes"
