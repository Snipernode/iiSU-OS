#!/usr/bin/env bash
# iisu-library: build the application index the shell reads.
#
# Emits JSON on stdout, and writes a copy to IISU_INDEX_OUT when that path is
# writable. One object per discovered application, regardless of which backend
# will eventually run it.
set -euo pipefail

IISU_INDEX_OUT="${IISU_INDEX_OUT:-/var/lib/iisu/library.json}"
IISU_SHELL_INDEX="${IISU_SHELL_INDEX:-/opt/iisu-os/shell/library.json}"
IISU_SCAN_DIRS="${IISU_SCAN_DIRS:-/usr/share/applications /usr/local/share/applications}"
IISU_MEDIA_DIRS="${IISU_MEDIA_DIRS:-/media /run/media/${SUDO_USER:-${USER:-iisu}}}"

MEDIA_EXTENSIONS='deb rpm apk exe AppImage sh run flatpakref'

json_escape() {
  printf '%s' "$1" | sed \
    -e 's/\\/\\\\/g' \
    -e 's/"/\\"/g' \
    -e 's/\t/\\t/g' \
    -e 's/\r/\\r/g' \
    -e ':a;N;$!ba;s/\n/\\n/g'
}

backend_for() {
  local lower
  lower="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"

  case "${lower}" in
    *.deb|*.rpm)  printf 'package' ;;
    *.apk)        printf 'android' ;;
    *.appimage)   printf 'native' ;;
    *.sh|*.run)   printf 'native' ;;
    *.flatpakref) printf 'flatpak' ;;
    *.exe)        printf 'win32' ;;
    *)            printf 'native' ;;
  esac
}

record() {
  local name="$1" path="$2" backend="$3" source="$4"
  printf '{"name": "%s", "path": "%s", "backend": "%s", "source": "%s"}' \
    "$(json_escape "${name}")" \
    "$(json_escape "${path}")" \
    "${backend}" \
    "${source}"
}

desktop_field() {
  sed -n "s/^$1=//p" "$2" | head -n 1
}

collect_desktop() {
  local file="$1"
  local name type hidden noshow

  name="$(desktop_field Name "${file}")"
  type="$(desktop_field Type "${file}")"
  hidden="$(desktop_field NoDisplay "${file}")"
  noshow="$(desktop_field NoShow "${file}")"

  [[ -n "${name}" ]] || return 0
  [[ "${type}" == "Application" ]] || return 0
  [[ "${hidden}" == "true" || "${noshow}" == "true" ]] && return 0

  record "${name}" "${file}" desktop system
}

collect_media() {
  local file="$1"
  local base stem

  base="$(basename "${file}")"
  stem="${base%.*}"
  [[ "${stem}" == "${base}" ]] && stem="${base}"

  record "${stem}" "${file}" "$(backend_for "${file}")" media
}

render() {
  local generated="$1"
  shift
  local first=1 rec

  printf '{\n  "version": 1,\n  "generated": "%s",\n  "applications": [\n' \
    "${generated}"

  for rec in "$@"; do
    [[ -n "${rec}" ]] || continue
    if [[ ${first} -eq 1 ]]; then
      first=0
    else
      printf ',\n'
    fi
    printf '    %s' "${rec}"
  done

  printf '\n  ]\n}\n'
}

main() {
  local -a records=()
  local dir file

  for dir in ${IISU_SCAN_DIRS}; do
    [[ -d "${dir}" ]] || continue
    while IFS= read -r file; do
      records+=("$(collect_desktop "${file}")")
    done < <(find "${dir}" -maxdepth 1 -name '*.desktop' -type f 2>/dev/null | sort)
  done

  for dir in ${IISU_MEDIA_DIRS}; do
    [[ -d "${dir}" ]] || continue
    while IFS= read -r file; do
      case "${file}" in
        *.desktop) continue ;;
        *.deb|*.rpm|*.apk|*.exe|*.AppImage|*.sh|*.run|*.flatpakref)
          records+=("$(collect_media "${file}")")
          ;;
      esac
    done < <(find "${dir}" -maxdepth 3 -type f \
      \( -name '*.deb' -o -name '*.rpm' -o -name '*.apk' -o -name '*.exe' \
         -o -name '*.AppImage' -o -name '*.sh' -o -name '*.run' \
         -o -name '*.flatpakref' \) 2>/dev/null | sort)
  done

  local generated
  generated="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

  local json
  json="$(render "${generated}" "${records[@]}")"

  printf '%s\n' "${json}"

  # The shell runs as Chromium on a file:// URL and cannot read /var/lib, so
  # publish a copy next to index.html as well.
  local dest
  for dest in "${IISU_INDEX_OUT}" "${IISU_SHELL_INDEX}"; do
    [[ -n "${dest}" ]] || continue
    install -d "$(dirname "${dest}")" 2>/dev/null || continue
    local tmp="${dest}.tmp.$$"
    if printf '%s\n' "${json}" >"${tmp}" 2>/dev/null; then
      mv -f "${tmp}" "${dest}" 2>/dev/null || rm -f "${tmp}"
    else
      rm -f "${tmp}"
    fi
  done
}

main "$@"
