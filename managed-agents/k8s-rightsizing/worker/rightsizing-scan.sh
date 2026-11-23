#!/usr/bin/env bash
# rightsizing-scan.sh <namespace> <deployment> <container>
# Reads usage from Prometheus (read-only HTTP API) and prints ONE JSON object with the
# current requests/limits, what the container actually used over the window, and a
# recommendation computed here, deterministically. The agent explains and proposes;
# it never does the math.
#
# Needs: kube-state-metrics + cAdvisor metrics and the kubernetes-mixin recording rules
# (kube-prometheus-stack ships them): node_namespace_pod_container:* and
# namespace_workload_pod:kube_pod_owner:relabel.
set -euo pipefail

NS="${1:?namespace}"; DEPLOY="${2:?deployment}"; CONTAINER="${3:?container}"
for v in "$NS" "$DEPLOY" "$CONTAINER"; do
  [[ "$v" =~ ^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$ ]] || { echo "invalid name: $v" >&2; exit 2; }
done

PROM="${PROMETHEUS_URL:?PROMETHEUS_URL}"   # e.g. http://kube-prometheus-stack-prometheus.monitoring:9090
WINDOW="${WINDOW:-14d}"                    # must fit Prometheus retention (default 15d)
MIN_HOURS="${MIN_HOURS:-168}"              # 7 days of data before any recommendation
EXTRA="${PROM_EXTRA_SELECTOR:-}"           # e.g. cluster="prod-eu" on a shared Prometheus/Thanos
CPU_PCT="${CPU_PERCENTILE:-0.9}"           # same default as the VPA recommender
MARGIN="${MARGIN:-1.15}"                   # VPA recommendation-margin-fraction 0.15
OOM_BUMP="${OOM_BUMP:-1.2}"                # VPA oom-bump-up-ratio
MEM_LIMIT_RATIO="${MEM_LIMIT_RATIO:-1.3}"  # only when the container already has a memory limit
MAX_DOWN="${MAX_DOWN:-0.5}"                # never cut more than 50% in one PR
TOLERANCE="${TOLERANCE:-0.15}"             # ignore changes smaller than 15%

SEL="namespace=\"$NS\",container=\"$CONTAINER\"${EXTRA:+,$EXTRA}"
OWN="namespace_workload_pod:kube_pod_owner:relabel{namespace=\"$NS\",workload=\"$DEPLOY\",workload_type=\"deployment\"${EXTRA:+,$EXTRA}}"
J="* on(namespace,pod) group_left() $OWN"   # keeps only pods owned by this Deployment (via its ReplicaSets)
CPU="node_namespace_pod_container:container_cpu_usage_seconds_total:sum_rate5m{$SEL}"
MEM="node_namespace_pod_container:container_memory_working_set_bytes{$SEL}"

ERRF=$(mktemp); trap 'rm -f "$ERRF"' EXIT   # q runs in a subshell: errors go through a file
q() {  # q <name> <promql> -> prints the scalar value of the first series, or "null"
  local out
  if ! out=$(curl -fsS --max-time 60 -G "$PROM/api/v1/query" --data-urlencode "query=$2" 2>&1); then
    echo "$1: ${out:0:200}" >> "$ERRF"; echo null; return
  fi
  echo "$out" | jq -r 'if .status != "success" then "null"
                       elif (.data.result | length) == 0 then "null"
                       else .data.result[0].value[1] end'
}

coverage=$(q coverage "count_over_time(max($CPU $J)[$WINDOW:1h])")
cpu_p=$(q cpu_percentile "quantile_over_time($CPU_PCT, max($CPU $J)[$WINDOW:5m])")
cpu_max=$(q cpu_max "max_over_time(max($CPU $J)[$WINDOW:5m])")
mem_peak=$(q memory_peak "max_over_time(max(max_over_time($MEM[5m]) $J)[$WINDOW:5m])")
oom=$(q oom "max_over_time(max(kube_pod_container_status_last_terminated_reason{$SEL,reason=\"OOMKilled\"} $J)[$WINDOW:5m])")
thr=$(q throttled "avg_over_time((sum(rate(container_cpu_cfs_throttled_periods_total{$SEL}[5m]) $J) / sum(rate(container_cpu_cfs_periods_total{$SEL}[5m]) $J))[$WINDOW:5m])")
req_cpu=$(q cpu_request "max(kube_pod_container_resource_requests{$SEL,resource=\"cpu\"} $J)")
req_mem=$(q memory_request "max(kube_pod_container_resource_requests{$SEL,resource=\"memory\"} $J)")
lim_cpu=$(q cpu_limit "max(kube_pod_container_resource_limits{$SEL,resource=\"cpu\"} $J)")
lim_mem=$(q memory_limit "max(kube_pod_container_resource_limits{$SEL,resource=\"memory\"} $J)")
replicas=$(q replicas "count(kube_pod_container_resource_requests{$SEL,resource=\"cpu\"} $J)")

jq -n \
  --arg ns "$NS" --arg deploy "$DEPLOY" --arg container "$CONTAINER" --arg window "$WINDOW" \
  --arg coverage "$coverage" --arg cpu_p "$cpu_p" --arg cpu_max "$cpu_max" --arg mem_peak "$mem_peak" \
  --arg oom "$oom" --arg thr "$thr" --arg req_cpu "$req_cpu" --arg req_mem "$req_mem" \
  --arg lim_cpu "$lim_cpu" --arg lim_mem "$lim_mem" --arg replicas "$replicas" \
  --argjson min_hours "$MIN_HOURS" --argjson margin "$MARGIN" --argjson oom_bump "$OOM_BUMP" \
  --argjson mem_limit_ratio "$MEM_LIMIT_RATIO" --argjson max_down "$MAX_DOWN" --argjson tol "$TOLERANCE" \
  --argjson cpu_pct "$CPU_PCT" \
  --argjson errors "$(jq -R . "$ERRF" | jq -s .)" '
  def num: if . == "null" or . == "" or . == "NaN" then null else tonumber end;
  def m(x): if x == null then null else (x * 1000 | ceil) end;                  # cores -> millicores
  def mi(x): if x == null then null else (x / 1048576 | ceil) end;              # bytes -> MiB
  def up(x; step): if x == null then null else ((x / step | ceil) * step) end;
  def changed(cur; rec): rec != null and (cur == null or cur == 0 or (((rec - cur) | fabs) / cur) >= $tol);

  ($coverage | num) as $hours
  | ($cpu_p | num) as $cpu_p | ($mem_peak | num) as $peak
  | ((($oom | num) // 0) > 0) as $oom_seen
  | ($thr | num) as $throttled
  | {cpu_request_m: m($req_cpu | num), cpu_limit_m: m($lim_cpu | num),
     memory_request_mi: mi($req_mem | num), memory_limit_mi: mi($lim_mem | num)} as $cur
  | (($hours // 0) >= $min_hours and $cpu_p != null and $peak != null and ($errors | length) == 0) as $ok

  # CPU: p90 of the busiest pod + 15%, rounded up to 10m; never below 10m.
  | (if $ok then ([up(m($cpu_p * $margin); 10), 10] | max) else null end) as $cpu_raw
  # Memory: the highest peak of the window (not a percentile: memory is not compressible) + 15%.
  | (if $ok then up(mi($peak * $margin); 16) else null end) as $mem_raw
  | (if $oom_seen and $mem_raw != null and $cur.memory_request_mi != null
       then ([$mem_raw, up($cur.memory_request_mi * $oom_bump; 16)] | max) else $mem_raw end) as $mem_oom
  # Guardrails: no cut on OOM or throttling; downward steps capped per PR.
  | (if $cpu_raw == null or $cur.cpu_request_m == null then $cpu_raw
     elif ($throttled // 0) > 0.10 then ([$cpu_raw, $cur.cpu_request_m] | max)
     else ([$cpu_raw, up($cur.cpu_request_m * (1 - $max_down); 10)] | max) end) as $cpu_rec
  | (if $mem_oom == null or $cur.memory_request_mi == null then $mem_oom
     elif $oom_seen then ([$mem_oom, $cur.memory_request_mi] | max)
     else ([$mem_oom, up($cur.memory_request_mi * (1 - $max_down); 16)] | max) end) as $mem_rec
  | (if $cur.memory_limit_mi == null or $mem_rec == null then null
     else ([up($mem_rec * $mem_limit_ratio; 16), $cur.memory_limit_mi] |
           if $oom_seen then max else .[0] end) end) as $mem_lim_rec
  | {
      namespace: $ns, deployment: $deploy, container: $container, window: $window,
      coverage_hours: $hours, coverage_ok: (($hours // 0) >= $min_hours),
      replicas_now: ($replicas | num),
      current: $cur,
      observed: {
        cpu_percentile: $cpu_pct, cpu_percentile_m: m($cpu_p), cpu_max_m: m($cpu_max | num),
        memory_peak_mi: mi($peak), oom_killed_in_window: $oom_seen,
        cpu_throttled_ratio: (if $throttled == null then null else ($throttled * 1000 | round) / 1000 end)
      },
      recommended: {
        cpu_request_m: $cpu_rec, memory_request_mi: $mem_rec, memory_limit_mi: $mem_lim_rec
      },
      change: {
        cpu_request: changed($cur.cpu_request_m; $cpu_rec),
        memory_request: changed($cur.memory_request_mi; $mem_rec),
        memory_limit: changed($cur.memory_limit_mi; $mem_lim_rec)
      },
      flags: ([
        (if ($hours // 0) < $min_hours then "low_coverage" else empty end),
        (if $oom_seen then "oom_seen" else empty end),
        (if ($throttled // 0) > 0.10 then "cpu_throttled" else empty end),
        (if $cpu_raw != null and $cpu_rec != null and $cpu_rec > $cpu_raw and ($throttled // 0) <= 0.10 then "cpu_step_capped" else empty end),
        (if $mem_oom != null and $mem_rec != null and $mem_rec > $mem_oom and ($oom_seen | not) then "memory_step_capped" else empty end),
        (if $cur.cpu_request_m == null or $cur.memory_request_mi == null then "no_requests_set" else empty end)
      ]),
      errors: $errors
    }'
