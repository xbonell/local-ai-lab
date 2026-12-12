#!/usr/bin/env bash
# Non-destructive host audit. Prints a report; with --write saves it to
# docs/preflight-report.md.
source "$(dirname "$0")/lib.sh"
report() {
  echo "# Preflight report — $(date -Iseconds)"; echo
  echo '```'
  echo "== OS";      . /etc/os-release; echo "$PRETTY_NAME ${BUILD_ID:-} | kernel $(uname -r)"
  echo "== CPU";     lscpu | grep -E 'Model name|^CPU\(s\)|Core\(s\) per socket|Thread' | sed 's/  */ /g'
  echo "   ISA: $(grep -o -wE 'avx2|avx512f|avx_vnni|fma|f16c' /proc/cpuinfo | sort -u | tr '\n' ' ')"
  echo "== RAM";     free -h | sed -n 1,3p
  echo "== GPU";     nvidia-smi --query-gpu=name,memory.total,memory.used,driver_version,compute_cap,pcie.link.gen.max,pcie.link.width.max --format=csv
  echo "   CUDA (driver): $(nvidia-smi | grep -oE 'CUDA [A-Za-z]* ?Version: [0-9.]+' | head -1)"
  echo "== GPU processes (program name only)"; nvidia-smi --query-compute-apps=process_name,used_memory --format=csv,noheader 2>/dev/null | awk -F", " '{n=$1; sub(/ .*/,"",n); sub(/.*\//,"",n); print n", "$2}' || true
  echo "== Docker";  docker version --format 'engine {{.Server.Version}} api {{.Server.APIVersion}}'; docker compose version
  docker info --format 'runtimes: {{range $k,$v := .Runtimes}}{{$k}} {{end}}| default {{.DefaultRuntime}} | root {{.DockerRootDir}} | CDI dirs {{.CDISpecDirs}}'
  echo "   daemon.json:"; sed 's/^/     /' /etc/docker/daemon.json 2>/dev/null || echo "     (none)"
  echo "== NVIDIA Container Toolkit"; command -v nvidia-ctk >/dev/null && nvidia-ctk --version | head -1 || echo "   not installed"
  ls -l /etc/cdi/ /var/run/cdi/ 2>/dev/null || echo "   no CDI specs"
  echo "== Containers"; docker ps --format '{{.Names}}\t{{.Status}}\t{{.Ports}}'
  echo "== Networks";   docker network ls --format '{{.Name}}' | tr '\n' ' '; echo
  echo "== Reverse proxy / DNS"
  command -v portless >/dev/null && { echo "   portless:"; portless list 2>/dev/null | sed 's/^/     /'; }
  resolvectl status 2>/dev/null | grep -E 'DNS Servers|Current DNS' | head -3 || true
  echo "== Listening TCP ports"; ss -tlnH | awk '{print $4}' | sed -E 's/.*:([0-9]+)$/\1/' | sort -un | tr '\n' ' '; echo
  echo "== Storage"; lsblk -o NAME,SIZE,TYPE,TRAN,MODEL,MOUNTPOINTS | grep -vE 'loop|zram'
  df -hT -x tmpfs -x devtmpfs -x efivarfs | sed 's/^/   /'
  echo '```'
}
if [[ "${1:-}" == --write ]]; then report > docs/preflight-report.md; ok "wrote docs/preflight-report.md"; else report; fi
