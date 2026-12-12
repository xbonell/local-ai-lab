#!/usr/bin/env bash
# Swap :current and :previous for an engine image.
source "$(dirname "$0")/lib.sh"
e=${1:?usage: rollback.sh lamq|llamacpp}; valid_engine "$e"
docker image inspect "local-ai-lab/$e:previous" >/dev/null 2>&1 || die "no previous image for $e"
[[ -z "$(running_engine)" ]] || die "stop the running engine first (make stop)"
docker tag "local-ai-lab/$e:current" "local-ai-lab/$e:rollback-tmp"
docker tag "local-ai-lab/$e:previous" "local-ai-lab/$e:current"
docker tag "local-ai-lab/$e:rollback-tmp" "local-ai-lab/$e:previous"
docker rmi "local-ai-lab/$e:rollback-tmp" >/dev/null
echo "$(date -Iseconds) $e rolled back" >> config/versions.log
ok "$e rolled back (run make start ENGINE=$e)"
