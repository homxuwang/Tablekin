#!/bin/bash
# Finder opens .command without an interactive shell's Node version manager.
set -eo pipefail
cd "$(dirname "$0")/backend"
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
if ! command -v node >/dev/null || ! node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 24 ? 0 : 1)'; then
  if [[ -s "${NVM_DIR:-$HOME/.nvm}/nvm.sh" ]]; then
    . "${NVM_DIR:-$HOME/.nvm}/nvm.sh" --no-use
    nvm use 24
  fi
fi
if ! command -v npm >/dev/null || ! node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 24 ? 0 : 1)'; then
  echo "请安装 Node.js 24（含 npm）后重试。" >&2
  exit 1
fi

case "${1:-}" in
  --check) task=deploy:check ;;
  --deploy) task=deploy ;;
  "")
    echo "将发布到 Cloudflare 正式环境：tablekin-api / tablekin-db"
    read -r -p "输入 deploy 并回车发布，直接回车仅检查：" answer
    case "$answer" in
      deploy) task=deploy ;;
      "") task=deploy:check ;;
      *) echo "已取消"; exit 0 ;;
    esac ;;
  *) echo '用法：bash deploy.command [--check|--deploy]' >&2; exit 2 ;;
esac
if [[ "$task" == deploy && -n "${GITHUB_ACTIONS:-}" ]]; then
  echo "GitHub Actions 仅运行检查。" >&2
  exit 1
fi
export WRANGLER_SEND_METRICS=false
npm ci --no-audit --no-fund
npm run "$task"
