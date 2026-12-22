#!/bin/bash

#******************************************************#
#******************** CREDENTIALS *********************#
#******************************************************#

# Sourced by the main script. Credentials are saved with "SETCREDENTIALS" outside of the
# script folder, so they can't end up in git:
#   macOS: login keychain | Linux: Secret Service (secret-tool) | otherwise: file only readable by the user
# Order of precedence: arguments, environment variables, saved credentials, fritzBoxShellConfig.sh

CRED_SERVICE="FritzBoxShell"
CRED_FILE="${XDG_CONFIG_HOME:-${HOME:-}/.config}/fritzBoxShell/credentials"

# Prints the type of the available keychain, or nothing
credKeychain() {
  if [ "$(uname)" = "Darwin" ]; then echo "macos"
  elif command -v secret-tool &> /dev/null; then echo "secret-tool"
  fi
}

# Values are base64 encoded so that special characters survive (this is NOT encryption)
credDecode() {
  if [ "$(uname)" = "Darwin" ]; then base64 -D; else base64 -d; fi
}

# credReadKeychain <name> - prints the encoded value
credReadKeychain() {
  case "$(credKeychain)" in
    macos) security find-generic-password -s "$CRED_SERVICE" -a "$1" -w 2>/dev/null ;;
    secret-tool) secret-tool lookup service "$CRED_SERVICE" account "$1" 2>/dev/null ;;
  esac
}

# credRead <name>
credRead() {
  local value
  value=$(credReadKeychain "$1")
  if [ -z "$value" ] && [ -r "$CRED_FILE" ]; then
    value=$(sed -n "s/^$1=//p" "$CRED_FILE")
  fi
  if [ -n "$value" ]; then printf '%s' "$value" | credDecode; fi
}

credDeleteKeychain() {
  case "$(credKeychain)" in
    macos) security delete-generic-password -s "$CRED_SERVICE" -a "$1" &>/dev/null ;;
    secret-tool) secret-tool clear service "$CRED_SERVICE" account "$1" &>/dev/null ;;
  esac
  return 0
}

credDeleteFile() {
  [ -f "$CRED_FILE" ] || return 0
  local rest
  rest=$(grep -v "^$1=" "$CRED_FILE")
  if [ -n "$rest" ]; then printf '%s\n' "$rest" > "$CRED_FILE"; else rm -f "$CRED_FILE"; fi
}

# credWrite <name> <value> <keychain|file> - the value is never passed as a process argument
credWrite() {
  local encoded
  encoded=$(printf '%s' "$2" | base64 | tr -d '\n')
  if [ "$3" = "file" ]; then
    credDeleteFile "$1"
    ( umask 077
      mkdir -p "$(dirname "$CRED_FILE")" && printf '%s=%s\n' "$1" "$encoded" >> "$CRED_FILE" && chmod 600 "$CRED_FILE" ) || return 1
    # Otherwise an old keychain entry would win over the file
    credDeleteKeychain "$1"
  else
    case "$(credKeychain)" in
      macos) printf 'add-generic-password -U -s %s -a %s -w %s\n' "$CRED_SERVICE" "$1" "$encoded" | security -i &>/dev/null ;;
      secret-tool) printf '%s' "$encoded" | secret-tool store --label="$CRED_SERVICE $1" service "$CRED_SERVICE" account "$1" ;;
    esac
    # Read back, because "security -i" does not report errors reliably
    [ "$(credReadKeychain "$1")" = "$encoded" ] || return 1
    credDeleteFile "$1"
  fi
}

credCheckDevice() {
  if [ "$1" != "Box" ] && [ "$1" != "Repeater" ]; then
    echo "Error: Unknown device '$1'. Use Box or Repeater." >&2
    return 1
  fi
}

# SETCREDENTIALS [Box|Repeater] [FILE]
setCredentials() {
  local device="${1:-Box}" store="keychain" user pw
  credCheckDevice "$device" || return 1
  if [ "$2" = "FILE" ]; then
    store="file"
  elif [ -n "$2" ]; then
    echo "Error: Unknown option '$2'. Only FILE is supported." >&2
    return 1
  elif [ -z "$(credKeychain)" ]; then
    store="file"
    echo "No system keychain found (on Linux: install libsecret-tools)."
  fi
  if [ "$store" = "file" ]; then
    echo "Credentials will be saved UNENCRYPTED in $CRED_FILE (only readable by your user)."
  fi

  read -r -p "Fritz!$device username: " user
  # Usually no user exists on a Fritz!Repeater
  if [ -z "$user" ] && [ "$device" = "Box" ]; then
    echo "Error: Empty username, nothing saved." >&2
    return 1
  fi
  IFS= read -r -s -p "Fritz!$device password: " pw
  echo ""
  if [ -z "$pw" ]; then
    echo "Error: Empty password, nothing saved." >&2
    return 1
  fi

  if [ -n "$user" ]; then
    credWrite "${device}USER" "$user" "$store" || { echo "Error: Username could not be saved (is the keychain locked?)." >&2; return 1; }
  else
    credDeleteKeychain "${device}USER"
    credDeleteFile "${device}USER"
  fi
  credWrite "${device}PW" "$pw" "$store" || { echo "Error: Password could not be saved (is the keychain locked?)." >&2; return 1; }
  echo "Credentials for Fritz!$device saved."
}

# DELETECREDENTIALS [Box|Repeater]
deleteCredentials() {
  local device="${1:-Box}" name
  credCheckDevice "$device" || return 1
  for name in "${device}USER" "${device}PW"; do
    credDeleteKeychain "$name"
    credDeleteFile "$name"
  done
  echo "Saved credentials for Fritz!$device deleted."
}

# Fills only what is not already set by environment variables
loadCredentials() {
  [[ -z "$BoxUSER" ]] && BoxUSER=$(credRead BoxUSER)
  [[ -z "$BoxPW" ]] && BoxPW=$(credRead BoxPW)
  [[ -z "$RepeaterUSER" ]] && RepeaterUSER=$(credRead RepeaterUSER)
  [[ -z "$RepeaterPW" ]] && RepeaterPW=$(credRead RepeaterPW)
  return 0
}
