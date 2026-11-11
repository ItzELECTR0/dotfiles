# >>> Photon CLI >>>
case ":$PATH:" in
  *:'/home/ELECTRO/.photon/bin':*) ;;
  *) export PATH="$PATH":'/home/ELECTRO/.photon/bin' ;;
esac
# <<< Photon CLI <<<

# >>> unsnooze >>>
unalias claude 2>/dev/null || true
claude() {
  if [ "${UNSNOOZE_ACTIVE}" = "1" ] || [ ! -f "/usr/lib/node_modules/unsnooze/bin/unsnooze.js" ]; then
    command claude "$@"
    return $?
  fi
  node "/usr/lib/node_modules/unsnooze/bin/unsnooze.js" _run claude "$@"
}

unalias codex 2>/dev/null || true
codex() {
  if [ "${UNSNOOZE_ACTIVE}" = "1" ] || [ ! -f "/usr/lib/node_modules/unsnooze/bin/unsnooze.js" ]; then
    command codex "$@"
    return $?
  fi
  node "/usr/lib/node_modules/unsnooze/bin/unsnooze.js" _run codex "$@"
}

unalias opencode 2>/dev/null || true
opencode() {
  if [ "${UNSNOOZE_ACTIVE}" = "1" ] || [ ! -f "/usr/lib/node_modules/unsnooze/bin/unsnooze.js" ]; then
    command opencode "$@"
    return $?
  fi
  node "/usr/lib/node_modules/unsnooze/bin/unsnooze.js" _run opencode "$@"
}

unalias agy 2>/dev/null || true
agy() {
  if [ "${UNSNOOZE_ACTIVE}" = "1" ] || [ ! -f "/usr/lib/node_modules/unsnooze/bin/unsnooze.js" ]; then
    command agy "$@"
    return $?
  fi
  node "/usr/lib/node_modules/unsnooze/bin/unsnooze.js" _run agy "$@"
}
# <<< unsnooze <<<

# Added by LM Studio CLI (lms)
export PATH="$PATH:/home/ELECTRO/.lmstudio/bin"
# End of LM Studio CLI section


# SLSsteam: Add wrapper to PATH
export PATH="$HOME/.local/share/SLSsteam/path:$PATH"
