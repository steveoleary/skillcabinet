#!/usr/bin/env bash
#
# Build SkillCabinet and install it to ~/Applications.
#
# On a new Mac, without cloning first:
#   curl -fsSL https://raw.githubusercontent.com/steveoleary/skillcabinet/main/install.sh | bash
# That clones to $SKILLCABINET_DIR (default ~/.local/src/skillcabinet), or pulls it if it's
# already there, then builds and installs from it.
#
# From a checkout:
#   ./install.sh            build, install to ~/Applications and launch
#   ./install.sh update     git pull, then install
#   ./install.sh build      build and ad-hoc sign the Release app only
#   ./install.sh test       run the unit tests
#   ./install.sh clean      remove local build output
#   ./install.sh uninstall  quit and remove the installed app
#
# INSTALL_DIR=/Applications ./install.sh   installs for every user instead.
#
# Needs Xcode (not just the Command Line Tools) and XcodeGen; with Homebrew, a missing
# XcodeGen is installed for you. The app itself needs Node 22.20+ for npx at run time.
#
set -euo pipefail

readonly APP_NAME="SkillCabinet"
readonly BUNDLE_ID="com.stevenoleary.SkillCabinet"
readonly REPO_URL="https://github.com/steveoleary/skillcabinet.git"
readonly INSTALL_DIR="${INSTALL_DIR:-${HOME}/Applications}"
readonly INSTALL_APP="${INSTALL_DIR}/${APP_NAME}.app"
# The .noindex suffix keeps Spotlight out of build output, so searching for
# the app finds only the installed copy rather than every Debug/Release build.
readonly DERIVED_DATA="build/dd.noindex"
readonly BUILT_APP="${DERIVED_DATA}/Build/Products/Release/${APP_NAME}.app"
readonly LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

die() {
  echo "error: $*" >&2
  exit 1
}

# ---- Bootstrap: run from a pipe or outside a checkout --------------------------------
script_dir=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [[ -z "${script_dir}" || ! -f "${script_dir}/project.yml" ]]; then
  src="${SKILLCABINET_DIR:-${HOME}/.local/src/skillcabinet}"
  command -v git >/dev/null 2>&1 || die "git is required"
  if [[ -d "${src}/.git" ]]; then
    echo "==> Updating ${src}"
    git -C "${src}" pull --ff-only
  else
    echo "==> Cloning ${REPO_URL} to ${src}"
    mkdir -p "$(dirname "${src}")"
    git clone --depth 1 "${REPO_URL}" "${src}"
  fi
  exec bash "${src}/install.sh" "$@"
fi
cd "${script_dir}"

# ---- Tools ------------------------------------------------------------------------------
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
    local xcode
    xcode="$(ls -d /Applications/Xcode*.app 2>/dev/null | sort -V | tail -1 || true)"
    [[ -n "${xcode}" ]] || die "full Xcode is required; install it or set DEVELOPER_DIR"
    printf '%s\n' "${xcode}/Contents/Developer"
  fi
}

ensure_xcodegen() {
  command -v xcodegen >/dev/null 2>&1 && return
  if command -v brew >/dev/null 2>&1; then
    echo "==> Installing XcodeGen with Homebrew"
    brew install xcodegen
  else
    die "XcodeGen is required: https://github.com/yonaskolb/XcodeGen (brew install xcodegen)"
  fi
}

check_node() {
  # Only a warning: the app finds npx itself and says so in Settings if it can't.
  local found=""
  for candidate in "${HOME}"/.nvm/versions/node/*/bin/npx /opt/homebrew/bin/npx /usr/local/bin/npx \
                   "${HOME}/.volta/bin/npx" "${HOME}/.local/share/mise/shims/npx" "${HOME}/.asdf/shims/npx"; do
    [[ -x "${candidate}" ]] && { found="${candidate}"; break; }
  done
  if [[ -z "${found}" ]]; then
    echo "note: no npx found in the usual places; SkillCabinet needs Node 22.20+ to run the skills CLI." >&2
  fi
}

# Build products are registered with Launch Services too, so `open -b` could launch a
# build-folder copy instead of the installed app. Unregister them.
forget_build_copies() {
  local app
  for app in "${DERIVED_DATA}"/Build/Products/*/"${APP_NAME}.app"; do
    [[ -d "${app}" ]] && "${LSREGISTER}" -u "${app}" 2>/dev/null || true
  done
}

generate_project() {
  ensure_xcodegen
  echo "==> Generating ${APP_NAME}.xcodeproj"
  xcodegen generate --quiet
}

# ---- Commands ---------------------------------------------------------------------------
build() {
  generate_project
  local xcode_dir
  xcode_dir="$(developer_dir)"

  echo "==> Building Release app"
  DEVELOPER_DIR="${xcode_dir}" xcodebuild \
    -project "${APP_NAME}.xcodeproj" \
    -scheme "${APP_NAME}" \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -derivedDataPath "${DERIVED_DATA}" \
    -quiet \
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
    -destination "platform=macOS" \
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
  check_node
  build
  stop_running

  mkdir -p "${INSTALL_DIR}"
  [[ -w "${INSTALL_DIR}" ]] || die "${INSTALL_DIR} is not writable"

  echo "==> Installing ${INSTALL_APP}"
  rm -rf "${INSTALL_APP}"
  ditto "${BUILT_APP}" "${INSTALL_APP}"
  codesign --verify --deep --strict "${INSTALL_APP}"
  "${LSREGISTER}" -f "${INSTALL_APP}"

  local other
  for other in "/Applications/${APP_NAME}.app" "${HOME}/Applications/${APP_NAME}.app"; do
    if [[ "${other}" != "${INSTALL_APP}" && -d "${other}" ]]; then
      echo "note: another copy is at ${other}; remove it so Spotlight and Launch Services open this one." >&2
    fi
  done

  open "${INSTALL_APP}"
  echo "Installed and launched ${INSTALL_APP}"
}

case "${1:-install}" in
  install)
    install_app
    ;;
  update)
    echo "==> Pulling"
    git pull --ff-only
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
    echo "usage: $0 [install|update|build|test|clean|uninstall]" >&2
    exit 2
    ;;
esac
