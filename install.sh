#!/usr/bin/env bash
#
# SkillCabinet build/install helper for macOS.
#
# Usage:
#   ./install.sh            build, (re)install to /Applications, and launch
#   ./install.sh build      build and ad-hoc sign the Release app
#   ./install.sh test       run the unit tests
#   ./install.sh clean      remove local build output
#   ./install.sh uninstall  stop and remove the installed app
#
set -euo pipefail

cd "$(dirname "$0")"

readonly APP_NAME="SkillCabinet"
readonly BUNDLE_ID="com.stevenoleary.SkillCabinet"
# The .noindex suffix keeps Spotlight out of build output, so searching for
# the app finds only the installed copy rather than every Debug/Release build.
readonly DERIVED_DATA="build/dd.noindex"
readonly BUILT_APP="${DERIVED_DATA}/Build/Products/Release/${APP_NAME}.app"
readonly INSTALL_APP="/Applications/${APP_NAME}.app"
readonly LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

die() {
  echo "error: $*" >&2
  exit 1
}

require_tool() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' is required but was not found"
}

developer_dir() {
  if [[ -n "${DEVELOPER_DIR:-}" && -x "${DEVELOPER_DIR}/usr/bin/xcodebuild" ]]; then
    printf '%s\n' "${DEVELOPER_DIR}"
    return
  fi

  local selected
  selected="$(xcode-select -p 2>/dev/null || true)"
  if [[ -x "${selected}/usr/bin/xcodebuild" ]]; then
    printf '%s\n' "${selected}"
  elif [[ -x "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild" ]]; then
    printf '%s\n' "/Applications/Xcode.app/Contents/Developer"
  else
    die "full Xcode is required; install it or set DEVELOPER_DIR"
  fi
}

# Build products are still registered with Launch Services, which means a
# notification click or `open -b` could launch a build-folder copy instead of
# the installed app. Unregister them so only /Applications answers.
forget_build_copies() {
  local app
  for app in "${DERIVED_DATA}"/Build/Products/*/"${APP_NAME}.app"; do
    [[ -d "${app}" ]] && "${LSREGISTER}" -u "${app}" 2>/dev/null || true
  done
}

generate_project() {
  require_tool xcodegen
  echo "==> Generating ${APP_NAME}.xcodeproj"
  xcodegen generate
}

build() {
  generate_project
  local xcode_dir
  xcode_dir="$(developer_dir)"

  echo "==> Building Release app"
  DEVELOPER_DIR="${xcode_dir}" xcodebuild \
    -project "${APP_NAME}.xcodeproj" \
    -scheme "${APP_NAME}" \
    -configuration Release \
    -derivedDataPath "${DERIVED_DATA}" \
    CODE_SIGNING_ALLOWED=NO \
    build

  [[ -d "${BUILT_APP}" ]] || die "build succeeded but ${BUILT_APP} was not found"

  echo "==> Applying ad-hoc signature"
  codesign --force --deep --sign - "${BUILT_APP}"
  codesign --verify --deep --strict "${BUILT_APP}"
  forget_build_copies
  echo "Built ${BUILT_APP}"
}

test_app() {
  generate_project
  local xcode_dir
  xcode_dir="$(developer_dir)"

  echo "==> Running tests"
  DEVELOPER_DIR="${xcode_dir}" xcodebuild \
    -project "${APP_NAME}.xcodeproj" \
    -scheme "${APP_NAME}" \
    -configuration Debug \
    -derivedDataPath "${DERIVED_DATA}" \
    CODE_SIGNING_ALLOWED=NO \
    test || { forget_build_copies; return 1; }
  forget_build_copies
}

stop_running() {
  osascript -e "tell application id \"${BUNDLE_ID}\" to quit" 2>/dev/null || true

  for _ in 1 2 3 4 5; do
    pgrep -x "${APP_NAME}" >/dev/null 2>&1 || return 0
    sleep 1
  done

  pkill -TERM -x "${APP_NAME}" 2>/dev/null || true
}

install_app() {
  build
  stop_running

  [[ -w /Applications ]] || die "/Applications is not writable"

  echo "==> Installing ${INSTALL_APP}"
  rm -rf "${INSTALL_APP}"
  ditto "${BUILT_APP}" "${INSTALL_APP}"
  codesign --verify --deep --strict "${INSTALL_APP}"

  "${LSREGISTER}" -f "${INSTALL_APP}"
  open "${INSTALL_APP}"
  echo "Installed and launched ${INSTALL_APP}"
}

case "${1:-install}" in
  install)
    install_app
    ;;
  build)
    build
    ;;
  test)
    test_app
    ;;
  clean)
    rm -rf "${DERIVED_DATA}"
    echo "Removed ${DERIVED_DATA}"
    ;;
  uninstall)
    stop_running
    rm -rf "${INSTALL_APP}"
    echo "Removed ${INSTALL_APP}"
    ;;
  *)
    echo "usage: $0 [install|build|test|clean|uninstall]" >&2
    exit 2
    ;;
esac
