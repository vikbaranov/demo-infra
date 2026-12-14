#!/usr/bin/env bash
# Checks the SSM reads and data sources of every stack under <stacks dir>/<scope>/<level>-<name>.
# A stack reads only lower levels and only the same or a wider scope (account > env > cluster).
set -euo pipefail

root="${1:-stacks}"
forbidden=" aws_lb aws_lb_target_group aws_eks_cluster aws_db_instance aws_vpc aws_subnets aws_subnet aws_security_group aws_iam_role aws_ecr_repository aws_secretsmanager_secret aws_s3_bucket aws_cloudfront_distribution aws_kms_key "

scope_rank() {
  case "$1" in
    account) echo 0 ;;
    env) echo 1 ;;
    cluster) echo 2 ;;
  esac
}

# Prints "ds <type>" for each data source and "param <string>" for each /infra/ string in an SSM data source.
# Prints "unresolved" for an SSM name or path that is not a string literal starting with /infra/.
extract() {
  awk '
    /^data "[a-z0-9_]+" / {
      match($0, /"[a-z0-9_]+"/)
      type = substr($0, RSTART + 1, RLENGTH - 2)
      print "ds " type
      in_ssm = (type == "aws_ssm_parameter" || type == "aws_ssm_parameters_by_path")
      depth = 0
    }
    in_ssm {
      line = $0
      if (line ~ /^[ \t]*(name|path)[ \t]*=/ && line !~ /=[ \t]*"\/infra\//) print "unresolved"
      while (match(line, /"\/infra\/[^"]*"/)) {
        print "param " substr(line, RSTART + 1, RLENGTH - 2)
        line = substr(line, RSTART + RLENGTH)
      }
      n = gsub(/\{/, "{", $0) - gsub(/\}/, "}", $0)
      depth += n
      if (depth <= 0) in_ssm = 0
    }
  ' "$1"
}

status=0
fail() {
  echo "$1"
  status=1
}

for dir in "$root"/*/*/; do
  dir="${dir%/}"
  stack="${dir#"$root"/}"
  scope="${stack%%/*}"
  level="${stack#*/}"
  level="${level%%-*}"
  for file in "$dir"/*.tf; do
    [ -e "$file" ] || continue
    while read -r kind value; do
      if [ "$kind" = unresolved ]; then
        fail "$file: $stack reads an SSM parameter with a name the check cannot resolve"
        continue
      fi
      if [ "$kind" = ds ]; then
        case "$forbidden" in
          *" $value "*) fail "$file: $stack uses data source $value: read the value from SSM" ;;
        esac
        continue
      fi
      # /infra/<env>/<region>/<name>/...
      IFS=/ read -r _ _ _ _ name _ <<<"$value"
      owner=""
      for candidate in "$root"/*/[0-9]-"$name"; do
        [ -d "$candidate" ] && owner="${candidate#"$root"/}"
      done
      if [ -z "$owner" ]; then
        fail "$file: $stack reads $value: no stack owns this parameter"
        continue
      fi
      owner_scope="${owner%%/*}"
      owner_level="${owner#*/}"
      owner_level="${owner_level%%-*}"
      if [ "$owner_level" -ge "$level" ]; then
        fail "$file: $stack reads $value of $owner: level $owner_level is not lower than level $level"
      fi
      if [ "$(scope_rank "$owner_scope")" -gt "$(scope_rank "$scope")" ]; then
        fail "$file: $stack reads $value of $owner: scope $owner_scope is narrower than $scope"
      fi
    done < <(extract "$file")
  done
done

exit "$status"
