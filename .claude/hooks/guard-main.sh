#!/bin/bash
# Claude Code の PreToolUse フック。
# main ブランチ上での git commit と、main への git push を止める（exit 2 でブロック）。
# 作業は Issue に紐づくブランチで行い、PR 経由で main にマージする（CLAUDE.md の「Git 運用ルール」）。
# 判断には、コマンドが操作するリポジトリ（git -C の指定先 → 先頭の cd 先 → プロジェクトのフォルダの順）を使う。

cmd=$(jq -r '.tool_input.command // ""')
# 引用符は外して判断する（git push origin "main" のような書き方も見つけるため）
cmd=$(printf '%s' "$cmd" | tr -d "\"'")

# git と git -C <フォルダ> のどちらの書き方にも合わせる
git_re='git([[:space:]]+-C[[:space:]]+[^[:space:];&|]+)?[[:space:]]+'

is_commit=false
is_push=false
printf '%s\n' "$cmd" | grep -Eq "(^|[;&|[:space:]])${git_re}commit" && is_commit=true
printf '%s\n' "$cmd" | grep -Eq "(^|[;&|[:space:]])${git_re}push" && is_push=true
if [ "$is_commit" = false ] && [ "$is_push" = false ]; then
  exit 0
fi

# 操作先のフォルダを探す
base="${CLAUDE_PROJECT_DIR:-.}"
dir=$(printf '%s\n' "$cmd" | grep -Eo 'git[[:space:]]+-C[[:space:]]+[^[:space:];&|]+' | head -1 | sed -E 's/^git[[:space:]]+-C[[:space:]]+//')
if [ -z "$dir" ]; then
  dir=$(printf '%s\n' "$cmd" | head -1 | sed -nE 's/^[[:space:]]*cd[[:space:]]+([^[:space:];&|]+).*/\1/p')
fi
case "$dir" in
  "~" | "~/"*) dir="$HOME${dir#\~}" ;;
esac
if [ -z "$dir" ]; then
  dir="$base"
fi
case "$dir" in
  /*) ;;
  *) dir="$base/$dir" ;;
esac
if [ ! -d "$dir" ]; then
  dir="$base"
fi

# コミットが1つもない（作ったばかりの）リポジトリでは、PR の土台になる最初のコミットと push を許す
if ! git -C "$dir" rev-parse --verify -q HEAD >/dev/null 2>&1; then
  exit 0
fi

branch=$(git -C "$dir" branch --show-current 2>/dev/null)

if [ "$is_commit" = true ] && [ "$branch" = "main" ]; then
  echo "main ブランチ上では commit できません。Issue を作り、'<type>/#<issue番号>-<説明>' のブランチを切ってから作業してください。" >&2
  exit 2
fi

if [ "$is_push" = true ]; then
  # git push の引数だけを見て、push 先に main が含まれるかを判定する。
  # 引数に使う文字（英数字・空白・記号の一部）が続く範囲だけを切り出し、
  # Issue や PR の本文にある push や main の文字には反応しないようにする。
  push_args=$(printf '%s\n' "$cmd" | LC_ALL=C grep -Eo "${git_re}push[[:alnum:][:space:]_./:+@=~^-]*")
  if [ "$branch" = "main" ] || printf '%s\n' "$push_args" | grep -Eq '[[:space:]:]main([[:space:]]|$)'; then
    echo "main への直接 push は禁止です。作業ブランチを push し、PR を作成してください。" >&2
    exit 2
  fi
fi

exit 0
