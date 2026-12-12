# Sourced by the shell harness and packager.
select_engine() {
  case "$1" in
    2.0) engine="${FACTORIO_20:-$HOME/Projects/factorio-versions/2.0.76-dl/factorio/bin/x64/factorio}" ;;
    2.1) engine="${FACTORIO_21:-/mnt/GamingSSD/SteamLibrary/steamapps/common/Factorio/bin/x64/factorio}" ;;
    *) echo "Unsupported Factorio version: $1" >&2; return 2 ;;
  esac
  engine="${2:-$engine}"
  read_data="$(cd "$(dirname "$engine")/../../data" && pwd)"
}
