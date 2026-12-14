#!/bin/bash
set -euo pipefail

if [[ $(uname -s) != Darwin ]]; then
  printf '此脚本仅适用于 macOS。\n' >&2
  exit 1
fi

if (( $# > 1 )); then
  printf '用法：%s [--from-source | 本地发布 ZIP 路径]\n' "$0" >&2
  exit 2
fi

app_name='任务喵.app'
install_dir=${DOUDO_INSTALL_DIR:-"$HOME/Applications"}
release_url='https://github.com/LostsM86/doudo/releases/latest/download/PetTodo-macos-universal.zip'
source=${1:-}

mkdir -p "$install_dir"
install_dir=$(cd "$install_dir" && pwd -P)
destination="$install_dir/$app_name"
if [[ -e "$destination" || -L "$destination" ]]; then
  printf '应用已存在于 %s。更新时请退出应用，然后用新版替换。\n' "$destination" >&2
  exit 1
fi

stage=$(mktemp -d "$install_dir/.doudo.XXXXXX")
trap 'rm -R -- "$stage"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ "$source" == --from-source ]]; then
  repo=$(cd "$(dirname "$0")/.." && pwd -P)
  "$repo/build.sh"
  /usr/bin/ditto "$repo/dist/$app_name" "$stage/$app_name"
else
  if [[ -z "$source" ]]; then
    source="$stage/PetTodo-macos-universal.zip"
    if ! curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
      --output "$source" "$release_url"; then
      printf '下载失败。请查看 GitHub Releases，或按照 README 从源码安装。\n' >&2
      exit 1
    fi
  elif [[ "$source" != /* ]]; then
    source="$PWD/$source"
  fi
  /usr/bin/ditto -x -k "$source" "$stage"
fi

staged_app="$stage/$app_name"
/usr/bin/codesign --verify --deep --strict -R='identifier "local.pettodo.widget"' "$staged_app"
# Move within the destination filesystem and leave an existing installation intact.
/bin/mv -n "$staged_app" "$install_dir/"
if [[ -e "$staged_app" ]]; then
  printf '应用已存在于 %s。\n' "$destination" >&2
  exit 1
fi
printf '已安装到 %s。可在 Finder 中打开。\n' "$destination"
