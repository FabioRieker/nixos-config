# Preview for fzf and fzf-tab: a directory as a tree, a text file with
# syntax colours, anything else as a short description.
target=${1/#\~/$HOME}
if [ -d "$target" ]; then
  exec eza --tree --level=2 --color=always --icons=always --group-directories-first -- "$target"
elif [ -f "$target" ]; then
  case $(file --brief --mime -- "$target") in
    text/* | application/json* | application/x-empty* | inode/x-empty*)
      exec bat --color=always --style=numbers --line-range=:300 -- "$target" ;;
    *)
      file --brief -- "$target"
      exec du -h -- "$target" ;;
  esac
fi
