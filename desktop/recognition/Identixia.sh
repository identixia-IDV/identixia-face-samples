#!/bin/sh
cd "$(dirname "$0")"
case "$(uname -m)" in
  aarch64|arm64) LIB=linux-aarch64 ;;
  *) LIB=linux-x86_64 ;;
esac
APP=bin/$LIB/Identixia
if [ ! -x "$APP" ]; then
  echo "This desktop product opens $APP." >&2
  exit 1
fi
export LD_LIBRARY_PATH="$PWD/sdk/deps/$LIB:$PWD/sdk/lib/$LIB${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "./$APP" "$@"
