# Project workflow, loaded by the .command entrypoint. No work runs when sourced.
# JOBS_INPUT_CHOICE_STYLE_BEGIN
# 只展示提示选项；不读取答案、不改变默认值、返回码或业务环境。
# URL仅供显示；纯文本日志传color=0。
# >>> Jobs Homebrew regional downloads >>>
# 仅在已决定下载时查出口。响应只取地区码，不记录 IP。
jobs_brew_region() {
  local region="" trace=""
  trace="$(/usr/bin/curl -q -fsS --proto '=https' --connect-timeout 2 --max-time 3 --max-filesize 4096 \
    https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null)" || trace=""
  region="$(printf '%s\n' "$trace" | LC_ALL=C /usr/bin/awk '/^loc=/{n++; if ($0 ~ /^loc=[A-Z][A-Z]$/) code=substr($0,5)} END{if (n==1) print code}')"
  case "$region" in XX|T1|'') printf '%s\n' unknown ;; *) printf '%s\n' "$region" ;; esac
}

# 保留用户环境和 brew.env 中的源、认证、代理与空值，不转发凭据。
jobs_brew_pinned() {
  local prefix="$1" cfg base="${XDG_CONFIG_HOME:-${HOMEBREW_XDG_CONFIG_HOME:-}}"
  local keys='HOMEBREW_(API_DOMAIN|BOTTLE_DOMAIN|ARTIFACT_DOMAIN(_NO_FALLBACK)?|BREW_GIT_REMOTE|CORE_GIT_REMOTE|NO_INSTALL_FROM_API|CURLRC|CURL_PATH|CURL_SPEED_(TIME|LIMIT)|DOCKER_REGISTRY_(BASIC_AUTH_)?TOKEN|GITHUB_PACKAGES_AUTH)'
  [ -z "${HOMEBREW_API_DOMAIN+x}\
${HOMEBREW_BOTTLE_DOMAIN+x}\
${HOMEBREW_ARTIFACT_DOMAIN+x}\
${HOMEBREW_ARTIFACT_DOMAIN_NO_FALLBACK+x}\
${HOMEBREW_CURLRC+x}\
${HOMEBREW_CURL_PATH+x}\
${HOMEBREW_DOCKER_REGISTRY_TOKEN+x}\
${HOMEBREW_DOCKER_REGISTRY_BASIC_AUTH_TOKEN+x}\
${HOMEBREW_GITHUB_PACKAGES_AUTH+x}\
${HOMEBREW_BREW_GIT_REMOTE+x}\
${HOMEBREW_CORE_GIT_REMOTE+x}\
${HOMEBREW_NO_INSTALL_FROM_API+x}\
${HOMEBREW_CURL_SPEED_TIME+x}\
${HOMEBREW_CURL_SPEED_LIMIT+x}" ] || return 0
  if [ -n "$base" ]; then base="$base/homebrew"; else base="$HOME/.homebrew"; fi
  for cfg in /etc/homebrew/brew.env "$prefix/etc/homebrew/brew.env" "$base/brew.env"; do
    [ -e "$cfg" ] || continue
    [ -r "$cfg" ] || return 0
    /usr/bin/grep -Eiq "^[[:space:]]*(export[[:space:]]+)?($keys|(http|https|all|no)_proxy)[[:space:]]*(=|$)" "$cfg" && return 0
  done
  return 1
}

# 只采信完整的首段与文件类型。探测样本不写入 Homebrew 缓存。
jobs_brew_sample() {
  local url="$1" family="$2" sample="$3" stats magic
  shift 3
  case "$url" in
    https://ghcr.io/v2/homebrew/core/*) set -- -H 'Authorization: Bearer QQ==' ;;
    *) set -- ;;
  esac
  stats="$(/usr/bin/curl -q -fsSL --proto '=https' --proto-redir '=https' "--$family" "$@" \
    --connect-timeout 2 --max-time 4 --range 0-65535 --max-filesize 65536 \
    -D "$sample.headers" -o "$sample" -w '%{http_code} %{size_download} %{speed_download}' "$url" 2>/dev/null)" || return 1
  case "$stats" in '206 65536 '*) ;; *) return 1 ;; esac
  LC_ALL=C /usr/bin/grep -Eiq '^content-range:[[:space:]]*bytes 0-65535/[0-9]+[[:space:]]*$' "$sample.headers" || return 1
  magic="$(/usr/bin/od -An -tx1 -N2 "$sample" | /usr/bin/tr -d '[:space:]')"
  case "$url/$magic" in *.json/7b*|*.json/5b*|*.tar.gz/1f8b|*/blobs/sha256:*/1f8b) ;; *) return 1 ;; esac
  stats="${stats##* }"
  printf '%s\n' "${stats%%.*}"
}

# 从当前 brew 解析的实际包名和摘要构造等价探测。未识别时仅验证 API。
jobs_brew_object() {
  local binary="$1" action="$2" item="" filename="" tag="" blob="" cached
  local cache="${HOMEBREW_CACHE:-$HOME/Library/Caches/Homebrew}"
  shift 2
  for cached in "$cache"/api/internal/packages.*.jws.json; do
    [ -f "$cached" ] || continue
    cached="${cached##*/}"
    case "$cached" in *[!a-zA-Z0-9._-]*) continue ;; esac
    mirror_path="api/internal/$cached"
    direct="https://formulae.brew.sh/$mirror_path"
    break
  done
  case "$action" in install|upgrade|reinstall|fetch) ;; *) return 0 ;; esac
  for item in "$@"; do
    case "$item" in --cask|--build-from-source|-s) return 0 ;; -*) item=""; continue ;; *) break ;; esac
  done
  if [ -z "$item" ] && [ "$action" = upgrade ]; then
    item="$("$binary" outdated --formula --quiet 2>/dev/null | /usr/bin/sed -n '1p')" || return 0
  fi
  item="${item#homebrew/core/}"
  case "$item" in ''|-*|*[!a-zA-Z0-9_.@-]*) return 0 ;; esac
  filename="$("$binary" --cache --formula "$item" 2>/dev/null)" || return 0
  filename="${filename##*/}"
  case "$filename" in *[!a-zA-Z0-9_.@-]*) return 0 ;; *--"$item"--*.bottle*.tar.gz) ;; *) return 0 ;; esac
  filename="${filename#*--}"
  tag="${filename%.bottle*}"
  tag="${tag##*.}"
  [ -x /usr/bin/jq ] || return 0
  blob="$("$binary" info --formula --json=v2 "$item" 2>/dev/null | /usr/bin/jq -er --arg tag "$tag" --arg name "$item" '
    .formulae[0] | select(.tap=="homebrew/core" and .name==$name) | .bottle.stable.files[$tag] |
    select(.sha256 | test("^[a-f0-9]{64}$")) | select(.url==("https://ghcr.io/v2/homebrew/core/"+($name | gsub("@";"/"))+"/blobs/sha256:"+ .sha256)) | .url' 2>/dev/null)" || return 0
  direct="$blob"
  mirror_path="${item//@/%40}-${filename#*--}"
}

# 同一组 IPv4/IPv6 并行试取。仅明确大陆出口时探测境内镜像，重试也遵守地区限制。
jobs_brew_routes() (
  [ -z "${ZSH_VERSION:-}" ] || setopt LOCAL_OPTIONS NO_NOMATCH
  local IFS=" " url=""
  local binary="$1" prefix region group groups root family work speed best=0 pid pids="" n=0
  local mirror_path=api/formula.jws.json direct=https://formulae.brew.sh/api/formula.jws.json
  local tuna=https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles ustc=https://mirrors.ustc.edu.cn/homebrew-bottles
  export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_API_AUTO_UPDATE_SECS=86400
  prefix="$("$binary" --prefix 2>/dev/null)" || return 1
  case "$prefix" in /*) ;; *) return 1 ;; esac
  if jobs_brew_pinned "$prefix"; then printf '%s\n' pinned; return 0; fi
  for url in "$@"; do
    case "$url" in
      "$binary"|homebrew/core/*|homebrew/cask/*) ;;
      */*|--dry-run|--help) printf '%s\n' pinned; return 0 ;;
    esac
  done
  region="${JOBS_DOWNLOAD_REGION:-$(jobs_brew_region)}"
  groups=direct
  case "$region" in
    CN|cn)
      groups="mirror direct"
      [ -z "${JOBS_BREW_AVOID:-}" ] && [ "${JOBS_BREW_RETRY_ROUND:-1}" = 1 ] || groups=all ;;
  esac
  jobs_brew_object "$@" || return 1
  work="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/jobs-brew-probe.XXXXXXXX")" || return 1
  trap '/bin/rm -f -- "$work"/probe*; /bin/rmdir "$work" 2>/dev/null || :' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  printf 'Homebrew 出口 %s，探测 %s\n' "$region" "$mirror_path" >&2
  : > "$work/probe0.ok" || return 1
  for group in $(printf '%s\n' "$groups"); do
    pids=""
    for root in official "$tuna" "$ustc"; do
      case "$group/$root" in direct/https:*|mirror/official) continue ;; esac
      [ "$groups" = direct ] || [ "$root" != "${JOBS_BREW_AVOID:-}" ] || continue
      url="$root/$mirror_path"
      [ "$root" != official ] || url="$direct"
      for family in ipv4 ipv6; do
        n=$((n+1))
        (
          speed="$(jobs_brew_sample "$url" "$family" "$work/probe$n")" || exit 0
          case "$speed" in ''|*[!0-9]*|0) exit 0 ;; esac
          printf '%s %s %s\n' "$speed" "$root" "$family" > "$work/probe$n.ok"
        ) &
        pids="$pids $!"
      done
    done
    for pid in $(printf '%s\n' "$pids"); do wait "$pid" || :; done
    best="$(/usr/bin/awk '($1>m){m=$1} END{printf "%.0f",m+0}' "$work"/probe*.ok 2>/dev/null)" || best=0
    [ "$best" -lt 131072 ] || break
    [ "$group" != mirror ] || printf 'Homebrew 首选线路不可用或低于 128 KiB/s，检测备用源。\n' >&2
  done
  [ "$best" -gt 0 ] || return 1
  LC_ALL=C /usr/bin/sort -nr "$work"/probe*.ok
)
# 下载配置仅在这次调用有效。原执行器留在当前 Shell，保留停止标记和安装归属。
jobs_brew_via_route() {
  local jobs_routes="" jobs_family="" jobs_source="" jobs_bps="" jobs_rc="" jobs_result=0
  local jobs_round="${JOBS_BREW_RETRY_ROUND:-1}" jobs_limit=32768 jobs_seconds=25
  local -a jobs_invocation
  jobs_invocation=("$@")
  while [ "$#" -gt 0 ]; do
    case "${1##*/}" in brew) break ;; esac
    shift
  done
  case "${2:-}" in
    update|upgrade|install|fetch|reinstall)
      jobs_routes="$(jobs_brew_routes "$@")" || {
        jobs_result=$?
        case "$jobs_result" in 129|130|143) return "$jobs_result" ;; esac
        printf '%s\n' 'Homebrew 未取得有效样本，沿用原下载配置。' >&2
      }
      ;;
  esac
  if [ -z "$jobs_routes" ] || [ "$jobs_routes" = pinned ]; then
    "${jobs_invocation[@]}"
    return $?
  fi
  case "$jobs_round" in ''|*[!0-9]*) jobs_round=1 ;; esac
  if [ "$jobs_round" -ge 3 ] && [ "$((jobs_round%3))" -eq 0 ]; then
    printf '%s\n' 'Homebrew 本轮使用原下载路径和默认速度限制。' >&2
    "${jobs_invocation[@]}"
    return $?
  fi
  if [ "$jobs_round" -gt 1 ]; then
    jobs_limit=8192
    jobs_seconds=45
    case "$jobs_routes" in *$'\n'*) jobs_routes="${jobs_routes#*$'\n'}" ;; esac
  fi
  IFS=' ' read -r jobs_bps jobs_source jobs_family <<< "${jobs_routes%%$'\n'*}"
  case "$jobs_source" in
    https://mirrors.*)
      local -x HOMEBREW_API_DOMAIN="$jobs_source/api"
      case " $* " in *' --cask '*|*' update '*) ;; *) local -x HOMEBREW_BOTTLE_DOMAIN="$jobs_source" ;; esac
      ;;
  esac
  printf 'Homebrew %s → %s (%s, %s KiB/s)\n' "$2" "$jobs_source" "$jobs_family" "$((jobs_bps/1024))" >&2
  jobs_rc="$(/usr/bin/mktemp "${TMPDIR:-/tmp}/jobs-brew-curl.XXXXXXXX")" || return 1
  if ! printf '%s\n' "--$jobs_family" '--connect-timeout 10' "--speed-time $jobs_seconds" "--speed-limit $jobs_limit" > "$jobs_rc"; then
    /bin/rm -f -- "$jobs_rc"
    return 1
  fi
  local -x HOMEBREW_CURLRC="$jobs_rc"
  "${jobs_invocation[@]}" || jobs_result=$?
  /bin/rm -f -- "$jobs_rc"
  return "$jobs_result"
}
# <<< Jobs Homebrew regional downloads <<<

jobs_url_format() {
  LC_ALL=en_US.UTF-8 /usr/bin/awk -v color="${1:-0}" -v lines="${2:-1}" '
    # URL 范围只在展示文本上识别；不会改写真实请求或输出数据。
    function urlInit() {
      urlPattern = "[A-Za-z][A-Za-z0-9+.-]*://[^[:space:]<>\"" sprintf("%c", 39) esc "]+"
      urlPunctuationCount = split("，|。|；|：|！|？|、|（|）|【|】|《|》|「|」|『|』|“|”|‘|’", urlPunctuation, "\\|")
    }
    function urlCount(value, token, total, idx) {
      total = 0
      for (idx = 1; idx <= length(value); idx++) if (substr(value, idx, 1) == token) total++
      return total
    }
    function urlTrim(value, idx, at, last) {
      for (idx = 1; idx <= urlPunctuationCount; idx++) {
        at = index(value, urlPunctuation[idx])
        if (at) value = substr(value, 1, at - 1)
      }
      while (length(value)) {
        last = substr(value, length(value), 1)
        if (index(".,;:!?", last) > 0 || (last == ")" && urlCount(value, ")") > urlCount(value, "(")) ||
            (last == "]" && urlCount(value, "]") > urlCount(value, "[")) || (last == "}" && urlCount(value, "}") > urlCount(value, "{"))) {
          value = substr(value, 1, length(value) - 1)
        } else break
      }
      return value
    }
    function urlClean(value, preserve, output, token, start, size) {
      gsub(esc "\\][^" esc sprintf("%c", 7) "]*(" sprintf("%c", 7) "|" esc "\\\\)", "", value)
      output = ""
      while (match(value, esc "\\[[0-?]*[ -/]*[@-~]")) {
        start = RSTART; size = RLENGTH; token = substr(value, start, size)
        output = output substr(value, 1, start - 1)
        if (preserve && token ~ /m$/) output = output token
        value = substr(value, start + size)
      }
      return output value
    }
    # 题干分段前临时遮蔽地址，地址里的 Enter、/、?、= 不参与选项识别。
    function urlProtect(value, output, at, size, token, marker, number, original) {
      urlProtectedCount = 0; output = ""; original = value; number = 0
      while (match(value, urlPattern)) {
        at = RSTART; size = RLENGTH; token = urlTrim(substr(value, at, size))
        do { marker = sprintf("%c", 2) "U" ++number sprintf("%c", 3) } while (index(original, marker))
        urlProtected[++urlProtectedCount] = token; urlMarkers[urlProtectedCount] = marker
        output = output substr(value, 1, at - 1) marker
        value = substr(value, at + length(token))
      }
      return output value
    }
    function urlRestore(value, idx, token, at) {
      for (idx = urlProtectedCount; idx > 0; idx--) {
        token = urlMarkers[idx]
        while ((at = index(value, token))) value = substr(value, 1, at - 1) urlProtected[idx] substr(value, at + length(token))
      }
      return value
    }
    # 保存原 SGR 的有效序列；RGB 中的零值不能误认为整体复位。
    function urlTrack(tokens, token, code, idx, total, reset, fields) {
      while (match(tokens, esc "\\[[0-9;:]*m")) {
        token = substr(tokens, RSTART, RLENGTH)
        tokens = substr(tokens, RSTART + RLENGTH)
        code = substr(token, 3, length(token) - 3); reset = (code == "")
        total = split(code, fields, ";")
        for (idx = 1; idx <= total; idx++) {
          if (fields[idx] == "0") reset = 1
          if ((fields[idx] == "38" || fields[idx] == "48" || fields[idx] == "58") && idx < total) {
            if (fields[idx + 1] == "2") idx += 4
            else if (fields[idx + 1] == "5") idx += 2
          }
        }
        if (reset) urlActive = ""
        urlActive = urlActive token
      }
    }
    # 用可见字符位置映射原 SGR，URL 内已有样式也会重新覆为绿下划线。
    function urlRender(value, output, visible, rest, key, at, size, token, idx, offset, url, inURL) {
      value = urlClean(value, color)
      if (!color) return value
      for (key in urlStyles) delete urlStyles[key]
      for (key in urlStarts) delete urlStarts[key]
      for (key in urlEnds) delete urlEnds[key]
      visible = ""; rest = value
      while (match(rest, esc "\\[[0-9;:]*m")) {
        at = RSTART; size = RLENGTH; token = substr(rest, at, size)
        visible = visible substr(rest, 1, at - 1)
        urlStyles[length(visible) + 1] = urlStyles[length(visible) + 1] token
        rest = substr(rest, at + size)
      }
      visible = visible rest; rest = visible; offset = 0
      while (match(rest, urlPattern)) {
        at = RSTART; size = RLENGTH; url = urlTrim(substr(rest, at, size))
        urlStarts[offset + at] = 1; urlEnds[offset + at + length(url) - 1] = 1
        offset += at + length(url) - 1; rest = substr(visible, offset + 1)
      }
      for (key in exitStarts) delete exitStarts[key]
      for (key in exitEnds) delete exitEnds[key]
      rest = visible; offset = 0
      while (match(rest, /(退出码|退出状态码|[Ee]xit [Cc]ode|命令返回)[[:space:]:=：为]*-?[0-9]+/)) {
        at = RSTART; size = RLENGTH; token = substr(rest, at, size)
        match(token, /-?[0-9]+$/); token = substr(token, RSTART)
        offset += at + size - 1
        exitStarts[offset - length(token) + 1] = (token + 0 == 0 ? "[1;32m" : "[1;31m")
        exitEnds[offset] = 1; rest = substr(visible, offset + 1)
      }
      output = ""; inURL = 0
      for (idx = 1; idx <= length(visible) + 1; idx++) {
        if (idx in urlStyles) {
          token = urlStyles[idx]; output = output token; urlTrack(token)
          if (inURL) output = output esc "[32;4m"
        }
        if (idx > length(visible)) break
        if (idx in urlStarts) { output = output esc "[32;4m"; inURL = 1 }
        if (!inURL && idx in exitStarts) output = output esc exitStarts[idx]
        output = output substr(visible, idx, 1)
        if (!inURL && idx in exitEnds) output = output esc "[0m" urlActive
        if (idx in urlEnds) { output = output esc "[0m" urlActive; inURL = 0 }
      }
      return output
    }
    BEGIN { esc = sprintf("%c", 27); first = 1; urlInit() }
    {
      if (lines == 2) {
        if (!first) printf "%s\n", urlRender(pending)
        pending = $0; first = 0
      } else {
        if (!lines && !first) printf "\n"
        printf "%s", urlRender($0)
        if (lines) printf "\n"
        first = 0
      }
    }
    END {
      if (lines == 2 && !first) {
        sub(sprintf("%c", 1) "$", "", pending)
        printf "%s", urlRender(pending)
      }
    }
  '
}
# URL仅供显示；纯文本日志传color=0。
jobs_url_stream() {
  local url_color=0
  if [ -t 1 ] && jobs_prompt_color_ready; then url_color=1; fi
  jobs_url_format "$url_color" "${1:-1}"
}
# 检查当前终端与调用环境，决定是否允许提示样式。
jobs_prompt_color_ready() {
  env | LC_ALL=C /usr/bin/grep -qiE '^(SOURCETREE|SOURCE_TREE)' && return 1
  [ -z "${NO_COLOR+x}" ] && [ -n "${TERM:-}" ] && [ "${TERM:-}" != dumb ] &&
    [ "${PLAIN_OUTPUT:-0}" != 1 ] && [ "${IS_SOURCETREE_RUNTIME:-0}" != 1 ]
}
# 使用原生 awk 按实际输出类型显示提示与普通文本。
jobs_prompt_format() {
  # 中文字符类按UTF-8字符处理，仅约束此awk进程，保留调用者locale。
  LC_ALL=en_US.UTF-8 /usr/bin/awk -v color="${1:-0}" -v lines="${2:-0}" -v question="${3:-0}" '
    # URL 范围只在展示文本上识别；不会改写真实请求或输出数据。
    function urlInit() {
      urlPattern = "[A-Za-z][A-Za-z0-9+.-]*://[^[:space:]<>\"" sprintf("%c", 39) esc "]+"
      urlPunctuationCount = split("，|。|；|：|！|？|、|（|）|【|】|《|》|「|」|『|』|“|”|‘|’", urlPunctuation, "\\|")
    }
    function urlCount(value, token, total, idx) {
      total = 0
      for (idx = 1; idx <= length(value); idx++) if (substr(value, idx, 1) == token) total++
      return total
    }
    function urlTrim(value, idx, at, last) {
      for (idx = 1; idx <= urlPunctuationCount; idx++) {
        at = index(value, urlPunctuation[idx])
        if (at) value = substr(value, 1, at - 1)
      }
      while (length(value)) {
        last = substr(value, length(value), 1)
        if (index(".,;:!?", last) > 0 || (last == ")" && urlCount(value, ")") > urlCount(value, "(")) ||
            (last == "]" && urlCount(value, "]") > urlCount(value, "[")) || (last == "}" && urlCount(value, "}") > urlCount(value, "{"))) {
          value = substr(value, 1, length(value) - 1)
        } else break
      }
      return value
    }
    function urlClean(value, preserve, output, token, start, size) {
      gsub(esc "\\][^" esc sprintf("%c", 7) "]*(" sprintf("%c", 7) "|" esc "\\\\)", "", value)
      output = ""
      while (match(value, esc "\\[[0-?]*[ -/]*[@-~]")) {
        start = RSTART; size = RLENGTH; token = substr(value, start, size)
        output = output substr(value, 1, start - 1)
        if (preserve && token ~ /m$/) output = output token
        value = substr(value, start + size)
      }
      return output value
    }
    # 保存原 SGR 的有效序列；RGB 中的零值不能误认为整体复位。
    function urlTrack(tokens, token, code, idx, total, reset, fields) {
      while (match(tokens, esc "\\[[0-9;:]*m")) {
        token = substr(tokens, RSTART, RLENGTH)
        tokens = substr(tokens, RSTART + RLENGTH)
        code = substr(token, 3, length(token) - 3); reset = (code == "")
        total = split(code, fields, ";")
        for (idx = 1; idx <= total; idx++) {
          if (fields[idx] == "0") reset = 1
          if ((fields[idx] == "38" || fields[idx] == "48" || fields[idx] == "58") && idx < total) {
            if (fields[idx + 1] == "2") idx += 4
            else if (fields[idx + 1] == "5") idx += 2
          }
        }
        if (reset) urlActive = ""
        urlActive = urlActive token
      }
    }
    # 用可见字符位置映射原 SGR，URL 内已有样式也会重新覆为绿下划线。
    function urlRender(value, output, visible, rest, key, at, size, token, idx, offset, url, inURL) {
      value = urlClean(value, color)
      if (!color) return value
      for (key in urlStyles) delete urlStyles[key]
      for (key in urlStarts) delete urlStarts[key]
      for (key in urlEnds) delete urlEnds[key]
      visible = ""; rest = value
      while (match(rest, esc "\\[[0-9;:]*m")) {
        at = RSTART; size = RLENGTH; token = substr(rest, at, size)
        visible = visible substr(rest, 1, at - 1)
        urlStyles[length(visible) + 1] = urlStyles[length(visible) + 1] token
        rest = substr(rest, at + size)
      }
      visible = visible rest; rest = visible; offset = 0
      while (match(rest, urlPattern)) {
        at = RSTART; size = RLENGTH; url = urlTrim(substr(rest, at, size))
        urlStarts[offset + at] = 1; urlEnds[offset + at + length(url) - 1] = 1
        offset += at + length(url) - 1; rest = substr(visible, offset + 1)
      }
      for (key in exitStarts) delete exitStarts[key]
      for (key in exitEnds) delete exitEnds[key]
      rest = visible; offset = 0
      while (match(rest, /(退出码|退出状态码|[Ee]xit [Cc]ode|命令返回)[[:space:]:=：为]*-?[0-9]+/)) {
        at = RSTART; size = RLENGTH; token = substr(rest, at, size)
        match(token, /-?[0-9]+$/); token = substr(token, RSTART)
        offset += at + size - 1
        exitStarts[offset - length(token) + 1] = (token + 0 == 0 ? "[1;32m" : "[1;31m")
        exitEnds[offset] = 1; rest = substr(visible, offset + 1)
      }
      output = ""; inURL = 0
      for (idx = 1; idx <= length(visible) + 1; idx++) {
        if (idx in urlStyles) {
          token = urlStyles[idx]; output = output token; urlTrack(token)
          if (inURL) output = output esc "[32;4m"
        }
        if (idx > length(visible)) break
        if (idx in urlStarts) { output = output esc "[32;4m"; inURL = 1 }
        if (!inURL && idx in exitStarts) output = output esc exitStarts[idx]
        output = output substr(visible, idx, 1)
        if (!inURL && idx in exitEnds) output = output esc "[0m" urlActive
        if (idx in urlEnds) { output = output esc "[0m" urlActive; inURL = 0 }
      }
      return output
    }
    # 明确等待输入的提示覆盖原样式，普通输出保留原样式和 URL 高亮。
    function render(value) {
      if (!question) return urlRender(value)
      value = urlClean(value, 0)
      return color && value != "" ? esc "[1;31m" value esc "[0m" : value
    }
    BEGIN { esc = sprintf("%c", 27); first = 1; urlInit() }
    {
      if (lines == 2) {
        if (!first) printf "%s\n", render(pending)
        pending = $0
        first = 0
        next
      }
      if (!lines && !first) printf "\n"
      printf "%s", render($0)
      if (lines) printf "\n"
      first = 0
    }
    END {
      if (lines == 2 && !first) {
        sub(sprintf("%c", 1) "$", "", pending)
        printf "%s", render(pending)
      }
    }
  '
}
# read 的命令替换会使 stdout 成为管道，按输入与提示所在 stderr 判断终端。
jobs_prompt_render() {
  local jobs_prompt_color=0
  if [ -t 0 ] && [ -t 2 ] && jobs_prompt_color_ready; then jobs_prompt_color=1; fi
  printf "%s" "$1" | jobs_prompt_format "$jobs_prompt_color" 0 1
}
# 仅放在显示链末端；tee 在此函数之前接收纯文本，不把 ANSI 写入日志。
jobs_prompt_stream() {
  local jobs_prompt_color=0
  if [ -t 1 ] && jobs_prompt_color_ready; then jobs_prompt_color=1; fi
  jobs_prompt_format "$jobs_prompt_color" 1
}
# 显示管道保留原末尾换行；只删除本轮追加的最后一个结束标记。
jobs_prompt_filter() {
  local jobs_prompt_color=0 jobs_prompt_question=0
  case "${1:-0}" in 1|2|--question) jobs_prompt_question=1 ;; esac
  if [ "${1:-0}" != 2 ] && [ -t 1 ] && jobs_prompt_color_ready; then jobs_prompt_color=1; fi
  { /bin/cat; printf '\001'; } | jobs_prompt_format "$jobs_prompt_color" 2 "$jobs_prompt_question"
}
# 仅包装原 printf/echo/print 展示，原参数、尾换行与显示命令退出码保持不变。
jobs_prompt_output() {
  local jobs_prompt_status=0 jobs_prompt_stderr=0 jobs_prompt_arg="" jobs_prompt_previous="" jobs_prompt_question=0
  if [ "${1:-}" = --question ]; then
    jobs_prompt_question=1
    if [ ! -t 0 ]; then jobs_prompt_question=2; fi
    shift
  fi
  if [ "${1:-}" = print ]; then
    for jobs_prompt_arg in "$@"; do
      case "$jobs_prompt_arg" in -?*u2*|-u2) jobs_prompt_stderr=1 ;; esac
      if [ "$jobs_prompt_previous" = -u ] && [ "$jobs_prompt_arg" = 2 ]; then jobs_prompt_stderr=1; fi
      jobs_prompt_previous="$jobs_prompt_arg"
      [ "$jobs_prompt_arg" != -- ] || break
    done
  fi
  if [ -n "${ZSH_VERSION:-}" ]; then
    if [ "$jobs_prompt_stderr" = 1 ]; then
      "$@" 2>&1 | jobs_prompt_filter "$jobs_prompt_question" >&2
      jobs_prompt_status=$(( ${pipestatus[1]} != 0 ? ${pipestatus[1]} : ${pipestatus[2]} ))
    else
      "$@" | jobs_prompt_filter "$jobs_prompt_question"
      jobs_prompt_status=$(( ${pipestatus[1]} != 0 ? ${pipestatus[1]} : ${pipestatus[2]} ))
    fi
  elif [ -n "${BASH_VERSION:-}" ]; then
    "$@" | jobs_prompt_filter "$jobs_prompt_question"
    jobs_prompt_status=$(( ${PIPESTATUS[0]} != 0 ? ${PIPESTATUS[0]} : ${PIPESTATUS[1]} ))
  else
    "$@" | jobs_prompt_filter "$jobs_prompt_question"
    jobs_prompt_status=$?
  fi
  return "$jobs_prompt_status"
}
# 仅替换日志 primitive 的 tee：磁盘同步追加纯文，终端保留非选项原色。
jobs_prompt_tee() {
  local jobs_prompt_log="$1" jobs_prompt_line="" jobs_prompt_newline=0
  while :; do
    jobs_prompt_line=""
    if IFS= read -r jobs_prompt_line; then jobs_prompt_newline=1; else jobs_prompt_newline=0; [ -n "$jobs_prompt_line" ] || break; fi
    if [ "$jobs_prompt_newline" = 1 ]; then
      { printf '%s\n' "$jobs_prompt_line"; printf '\001'; } | jobs_prompt_format 0 2 >> "$jobs_prompt_log" || return $?
      printf '%s\n' "$jobs_prompt_line" | jobs_prompt_filter || return $?
    else
      { printf '%s' "$jobs_prompt_line"; printf '\001'; } | jobs_prompt_format 0 2 >> "$jobs_prompt_log" || return $?
      printf '%s' "$jobs_prompt_line" | jobs_prompt_filter || return $?
    fi
  done
}
# JOBS_INPUT_CHOICE_STYLE_END

source "${${(%):-%x}:A:h:h}/【MacOS】FlutterSDK网络适配.zsh/【MacOS】FlutterSDK网络适配.zsh" || return 1
JOBS_HARMONY_REPO='https://gitcode.com/CPF-Flutter/flutter_flutter.git'
JOBS_HARMONY_REF='3.35.7+ohos-1.0.5'

# 同时输出业务状态和可搜索的纯文本日志。
jobs_note() {
  local message="$*" color='0;34'
  case "$message" in
    '✖'*) color='1;31' ;;
    '⚠'*) color='1;33' ;;
    '✔'*) color='1;32' ;;
    '━━━━━━━━━━ 来源'*) color='1;36' ;;
  esac
  if [[ -t 1 && -n "${TERM:-}" && "$TERM" != dumb && -z "${NO_COLOR+x}" ]]; then
    printf '\033[%sm%s\033[0m\n' "$color" "$message"
  else
    print -r -- "$message"
  fi
  [[ -z "${LOG_FILE:-}" ]] || print -r -- "$*" >> "$LOG_FILE"
  return 0
}
# 显示失败原因并返回失败，交由上层保留真实退出码。
jobs_error() {
  jobs_note "✖ $*" >&2
  return 1
}
# 保留标准输入给外部工具，把输出同步落盘且保留原始失败状态。
jobs_run() {
  if [[ -z "${LOG_FILE:-}" ]]; then
    "$@"
    return $?
  fi
  local -a results
  "$@" 2>&1 | jobs_prompt_tee "$LOG_FILE"
  results=("${pipestatus[@]}")
  (( results[1] == 0 )) || return "${results[1]}"
  return "${results[2]}"
}
# 记录来源和目标后再开始下载，不把凭据或查询参数写入日志。
jobs_source() {
  local object="$1" url="$2" target="$3" safe=''
  safe="${url%%\?*}"
  safe="${safe%%\#*}"
  [[ "$safe" != *://*@* ]] || safe="${safe%%://*}://${safe#*@}"
  jobs_note '━━━━━━━━━━ 来源 ━━━━━━━━━━'
  jobs_note "对象：$object"
  jobs_note "来源地址：$safe"
  jobs_note "目标位置：$target"
}
# 输入只作为数据读取，EOF 必须取消，不能当成默认确认。
jobs_read() {
  jobs_prompt_output --question print -u2 -n -r -- "$1"
  IFS= read -r REPLY || { jobs_error '输入结束，已取消。'; return 130; }
}
# 可选附加动作默认跳过。
jobs_optional() {
  jobs_read "$(jobs_prompt_render "$1（回车跳过；任意非空输入执行）：")" || return 130
  [[ -n "$REPLY" ]]
}
# 解开 Finder 拖入路径的引号和反斜杠，不执行路径内命令。
jobs_normalize_path() {
  setopt LOCAL_OPTIONS EXTENDED_GLOB
  local value="$1"
  # zsh dequoting understands Finder's escaped spaces; it never evaluates commands.
  value="${value##[[:space:]]#}"
  value="${value%%[[:space:]]#}"
  value="${(Q)value}"
  [[ "$value" != '~/'* ]] || value="$HOME/${value#\~/}"
  [[ -n "$value" && "$value" != *[[:cntrl:]]* ]] || return 1
  print -r -- "${value:A}"
}
# 只接受可写现有工程，持续重试空输入并拒绝配置符号链接。
jobs_choose_project() {
  local supplied="${1:-}" candidate=""
  while true; do
    if [[ -z "$supplied" ]]; then
      jobs_read '拖入或输入 Flutter 工程根目录（不能为空；Ctrl+C 取消）：' || return $?
      supplied="$REPLY"
    fi
    candidate="$(jobs_normalize_path "$supplied")" || candidate=""
    if [[ -n "$candidate" && "$candidate" != / && "$candidate" != "${HOME:A}" &&
          -d "$candidate/lib" && -f "$candidate/pubspec.yaml" && -w "$candidate" ]]; then
      # Do not let a project symlink redirect configuration into a different project.
      local component
      for component in .fvm .jobs-flutter .vscode .gitignore .fvmrc ohos; do
        [[ ! -L "$candidate/$component" ]] || { jobs_error "工程配置不可为符号链接：$candidate/$component"; return 1; }
      done
      typeset -g PROJECT_ROOT="$candidate"
      jobs_note "✔ 目标工程：$PROJECT_ROOT"
      return 0
    fi
    jobs_note '请输入可写的 Flutter 工程根目录，须有 pubspec.yaml 和 lib/；不会因连续回车退出。'
    supplied=""
  done
}
# 参数与 JSON 交给本包配置模块处理，避免拼接可执行源码。
jobs_config() {
  "$JOBS_PYTHON_BIN" "$SCRIPT_DIR/Scripts/project_config.py/project_config.py" "$@"
}
# 固定鸿蒙来源，沿用可识别的鸿蒙版本；其它绑定须明确授权切换。
jobs_choose_sdk() {
  local current="" old_family="" old_ref="" default_ref="$JOBS_HARMONY_REF"
  current="$(jobs_config current "$PROJECT_ROOT")" || return 1
  old_family="${current%%$'\n'*}"
  [[ "$current" != *$'\n'* ]] || old_ref="${current#*$'\n'}"
  if [[ "$old_family" == harmony && -n "$old_ref" ]]; then
    default_ref="$old_ref"
  elif [[ -f "$PROJECT_ROOT/.fvmrc" || -f "$PROJECT_ROOT/.fvm/fvm_config.json" ]]; then
    jobs_note '工程已有其它 Flutter / 自定义 SDK 绑定；切换会改变此工程使用的 SDK，先保存源码。'
    jobs_read '精确输入 YES 切换本工程到鸿蒙适配 SDK；其它输入取消：' || return $?
    [[ "$REPLY" == YES ]] || return 130
  fi
  typeset -g JOBS_SDK_FAMILY=harmony JOBS_SDK_REPO="$JOBS_HARMONY_REPO" JOBS_INSTALL_MODE=fvm
  jobs_note "鸿蒙 SDK 来源：$JOBS_SDK_REPO"
  while true; do
    jobs_read "$(jobs_prompt_render "鸿蒙版本 / tag / 分支（回车=${default_ref}）：")" || return $?
    JOBS_SDK_REF="${REPLY:-$default_ref}"
    if [[ "$JOBS_SDK_REF" =~ '^[a-zA-Z0-9][a-zA-Z0-9._+-]*$' && "$JOBS_SDK_REF" != *..* ]]; then
      break
    fi
    jobs_note '版本只接受英文字母、数字、点、下划线、加减号，不能包含连续点。'
  done
}
# 验证 FVM 与项目绑定能力，缺失时沿已验证 Homebrew 通道安装一次。
jobs_ensure_fvm() {
  typeset -g JOBS_FVM_BIN="$(command -v fvm 2>/dev/null)"
  if [[ -z "$JOBS_FVM_BIN" ]]; then
    jobs_source 'FVM（btwld/fvm tap）' 'https://github.com/btwld/homebrew-fvm' '当前 Homebrew 前缀'
    jobs_note '缺少 FVM，将通过官方文档列出的 btwld/fvm tap 安装独立 FVM。'
    jobs_read "$(jobs_prompt_render '回车安装 FVM；任意非空输入取消：')" || return $?
    [[ -z "$REPLY" ]] || return 130
    jobs_brew_via_route jobs_run env HOMEBREW_NO_AUTO_UPDATE=1 "$JOBS_HOMEBREW_BIN" install btwld/fvm/fvm || return $?
    rehash
    JOBS_FVM_BIN="$(command -v fvm)" || return 1
  fi
  jobs_command_fvm_runtime "$JOBS_FVM_BIN" || return $?
  jobs_run "$JOBS_FVM_BIN" --version || { jobs_error "FVM 不健康：$JOBS_FVM_BIN；请修复后重试。"; return 1; }
  local help_text=""
  help_text="$("$JOBS_FVM_BIN" use --help)" || return $?
  [[ "$help_text" == *--skip-pub-get* && "$help_text" == *--skip-setup* ]] || {
    jobs_error 'FVM 版本过旧；请按 README 升级到支持项目配置的 FVM 3/4 后重试。'; return 1
  }
}
# Git 不弹出凭据交互，传输无进展时返回失败，不改全局 Git 配置。
jobs_git() {
  GIT_TERMINAL_PROMPT=0 /usr/bin/git -c http.lowSpeedLimit=1024 -c http.lowSpeedTime=60 "$@"
}
# 把明确 ref 解析成不可变 commit，拒绝不存在或同名 tag / 分支。
# 失败尝试的部分stdout只作诊断，避免污染成功后的ref机器解析。
jobs_harmony_remote_once() {
  local remote_output="" remote_code=0
  remote_output="$(jobs_git ls-remote "$JOBS_SDK_REPO" "refs/tags/$JOBS_SDK_REF" "refs/tags/$JOBS_SDK_REF^{}" "refs/heads/$JOBS_SDK_REF")" || remote_code=$?
  if (( remote_code )); then
    [[ -z "$remote_output" ]] || print -u2 -r -- "$remote_output"
    return "$remote_code"
  fi
  print -r -- "$remote_output"
}
# 将明确 Harmony 分支或引用解析到可验证提交。
jobs_resolve_harmony_commit() {
  local remote="" sha="" ref="" tag="" peeled="" branch=""
  remote="$(JOBS_SDK_GIT_REF=HEAD jobs_command_sdk_git '鸿蒙 SDK ref 获取' '' "$JOBS_SDK_REF" jobs_harmony_remote_once)" || return $?
  while IFS=$'\t' read -r sha ref; do
    case "$ref" in
      "refs/tags/$JOBS_SDK_REF") tag="$sha" ;;
      "refs/tags/$JOBS_SDK_REF^{}") peeled="$sha" ;;
      "refs/heads/$JOBS_SDK_REF") branch="$sha" ;;
    esac
  done <<< "$remote"
  [[ -z "$tag" || -z "$branch" ]] || { jobs_error '远端有同名 tag 与分支，请选无歧义的版本。'; return 1; }
  JOBS_SDK_COMMIT="${peeled:-${tag:-$branch}}"
  [[ "$JOBS_SDK_COMMIT" =~ '^[0-9a-f]{40}$' ]] || { jobs_error '远端不存在所选 ref，未下载 SDK。'; return 1; }
  JOBS_SDK_GIT_REF="refs/heads/$JOBS_SDK_REF"
  [[ -z "$tag" ]] || JOBS_SDK_GIT_REF="refs/tags/$JOBS_SDK_REF"
  JOBS_FVM_VERSION="custom_jobs_ohos_$JOBS_SDK_COMMIT"
}
# 原子发布完整 SDK，仅复用来源、commit 与源码状态均匹配的缓存。
jobs_clone_harmony() (
  setopt LOCAL_TRAPS
  local target="$JOBS_FVM_CACHE/versions/$JOBS_FVM_VERSION" stage="" actual="" origin="" dirty=""
  if [[ -e "$target" || -L "$target" ]]; then
    [[ -d "$target/.git" && ! -L "$target" ]] || { jobs_error "缓存目标不是独立 Git SDK：$target"; return 1; }
    actual="$(jobs_git -C "$target" rev-parse HEAD)" || return 1
    origin="$(jobs_git -C "$target" remote get-url origin)" || return 1
    [[ "$actual" == "$JOBS_SDK_COMMIT" && "$origin" == "$JOBS_SDK_REPO" && -x "$target/bin/flutter" ]] || {
      jobs_error "已有缓存的来源或 commit 不符，不覆盖：$target"; return 1
    }
    dirty="$(jobs_git -C "$target" status --porcelain --untracked-files=no)" || {
      jobs_error "无法检查 SDK 缓存状态，不当作干净缓存复用：$target"; return 1
    }
    [[ -z "$dirty" ]] || {
      jobs_error "SDK 缓存有源码改动，不复用：$target"; return 1
    }
    return 0
  fi
  mkdir -p "$JOBS_FVM_CACHE/versions" || return 1
  stage="$(mktemp -d "$JOBS_FVM_CACHE/versions/.jobs-download.XXXXXX")" || return 1
  trap '[[ -z "$stage" ]] || rm -rf -- "$stage"' EXIT
  trap 'exit 130' INT TERM HUP
  # Flutter version detection needs complete refs/history; do not shallow clone.
  jobs_source "Flutter OH $JOBS_SDK_REF / $JOBS_SDK_COMMIT" "$JOBS_SDK_REPO" "$target"
  jobs_run jobs_git clone --no-checkout "$JOBS_SDK_REPO" "$stage/sdk" || return $?
  jobs_run jobs_git -C "$stage/sdk" checkout --detach "$JOBS_SDK_COMMIT" || return $?
  [[ -x "$stage/sdk/bin/flutter" ]] || { jobs_error '下载内容缺少 Flutter 入口。'; return 1; }
  # Atomic, no-clobber publication. Never merge into an existing SDK directory.
  "$JOBS_PYTHON_BIN" - "$stage/sdk" "$target" <<'PY'
import os, sys
if os.path.lexists(sys.argv[2]):
    raise SystemExit('SDK 目标已被其它进程创建，请重试')
os.rename(sys.argv[1], sys.argv[2])
PY
)
# 只绑定项目 FVM，不执行 fvm global 或写 Flutter 全局 PATH。
# 已有缓存先作本地校验；来源冲突或源码修改立即返回，不反复下载覆盖。
jobs_prepare_harmony_source() {
  local target="$JOBS_FVM_CACHE/versions/$JOBS_FVM_VERSION"
  if [[ -e "$target" || -L "$target" ]]; then
    jobs_clone_harmony
  else
    jobs_command_sdk_git '鸿蒙 SDK 源码获取' '' "$JOBS_SDK_REF" jobs_clone_harmony
  fi
}
# 准备所选 SDK 绑定，失败保留已有环境并阻止后续步骤。
jobs_setup_sdk_impl() {
  cd -- "$PROJECT_ROOT" || return 1
  JOBS_FVM_CACHE="$HOME/Library/Caches/JobsFlutter/fvm/$JOBS_SDK_FAMILY"
  JOBS_SDK_COMMIT=""
  JOBS_FVM_VERSION="$JOBS_SDK_REF"
  jobs_source "Flutter OH $JOBS_SDK_REF" "$JOBS_SDK_REPO" "$JOBS_FVM_CACHE"
  jobs_resolve_harmony_commit || return $?
  jobs_note "核实 commit：$JOBS_SDK_COMMIT"
  jobs_note "将下载 / 复用 $JOBS_SDK_FAMILY：$JOBS_SDK_REF；模式：$JOBS_INSTALL_MODE"
  jobs_note "FVM 缓存：$JOBS_FVM_CACHE；工程：$PROJECT_ROOT"
  jobs_read "$(jobs_prompt_render '回车确认本次 SDK 准备；任意非空输入取消：')" || return $?
  [[ -z "$REPLY" ]] || return 130
  jobs_config fvm "$PROJECT_ROOT" "$JOBS_FVM_CACHE" "$JOBS_SDK_REPO" || return $?
  # Explicit environment agrees with project config, overriding inherited FVM globals.
  export FVM_CACHE_PATH="$JOBS_FVM_CACHE" FVM_FLUTTER_URL="$JOBS_SDK_REPO" FVM_USE_GIT_CACHE=false
  jobs_prepare_harmony_source || return $?
  # use installs missing versions itself. Installing stable first would duplicate the pinned SDK.
  jobs_config binding-check "$PROJECT_ROOT" || return $?
  jobs_run "$JOBS_FVM_BIN" use "$JOBS_FVM_VERSION" --skip-setup --skip-pub-get || return $?
  [[ -x "$PROJECT_ROOT/.fvm/flutter_sdk/bin/flutter" ]] || { jobs_error 'FVM 未生成可用的工程 SDK 链接。'; return 1; }
  JOBS_SDK_PATH="${PROJECT_ROOT}/.fvm/flutter_sdk"
  JOBS_SDK_PATH="${JOBS_SDK_PATH:A}"
  [[ "$JOBS_SDK_PATH" == "${JOBS_FVM_CACHE:A}/versions/"* ]] || { jobs_error 'FVM 链接未指向所选隔离缓存。'; return 1; }
  JOBS_FVM_VERSION="${JOBS_SDK_PATH:t}"
  JOBS_SDK_COMMIT="$(jobs_git -C "$JOBS_SDK_PATH" rev-parse HEAD)" || return $?
  jobs_command_sdk 'Flutter / Dart 初始化' "$JOBS_SDK_PATH" "$JOBS_SDK_REF" "$JOBS_SDK_PATH/bin/flutter" --version || return $?
  if [[ "$JOBS_SDK_FAMILY" == harmony ]]; then
    local build_help=""
    build_help="$("$JOBS_SDK_PATH/bin/flutter" build -h)" || return $?
    [[ "$build_help" == *hap* ]] || { jobs_error '所选 Flutter 未提供 build hap，停止鸿蒙配置。'; return 1; }
  fi
}
# SDK 准备失败时恢复原工程绑定，下载缓存留作诊断和重试。
jobs_restore_binding() {
  jobs_config binding-restore "$PROJECT_ROOT" "$JOBS_BINDING_BACKUP" || return 1
  jobs_note '已恢复本次操作前的 .fvmrc、FVM 元数据和 SDK 链接；下载缓存及备份保留。'
}
# 恢复失败保留完整快照，只有已完成恢复或成功绑定才移除临时快照。
jobs_finish_binding() {
  local result="$1"
  if (( result != 0 )) && ! jobs_restore_binding; then
    jobs_note "⚠ 自动恢复失败，完整恢复快照已保留：$JOBS_BINDING_BACKUP"
    return "$result"
  fi
  rm -rf -- "$JOBS_BINDING_BACKUP"
  return "$result"
}
# 在下载与 FVM 改写前留存绑定快照，并处理信号中断。
jobs_setup_sdk() {
  setopt LOCAL_TRAPS
  local JOBS_BINDING_BACKUP="" result=0
  JOBS_BINDING_BACKUP="$(mktemp -d "${TMPDIR:-/tmp}/JobsFlutterBinding.XXXXXX")" || return 1
  if ! jobs_config binding-save "$PROJECT_ROOT" "$JOBS_BINDING_BACKUP"; then
    rm -rf -- "$JOBS_BINDING_BACKUP"
    return 1
  fi
  # `return` in a zsh signal trap can make the interrupted caller report success.
  # Cancellation must terminate the script after exactly one recovery attempt.
  trap 'trap "" INT TERM HUP; jobs_finish_binding 130; exit 130' INT TERM HUP
  jobs_setup_sdk_impl || result=$?
  jobs_finish_binding "$result"
}
# 复用随包参考实现，分别准备真机工具或模拟器工具及镜像。
jobs_prepare_harmony() {
  emulate -L zsh
  setopt PIPE_FAIL NO_NOMATCH
  source "$SCRIPT_DIR/Scripts/【MacOS】CreateHarmonySimulator.zsh/【MacOS】CreateHarmonySimulator.zsh" || return $?
  hs_show_intro
  hs_check_host || return $?
  hs_initialize_log || return $?
  jobs_read "$(jobs_prompt_render '鸿蒙工具：回车准备工具及镜像；输入 device 仅准备工具（使用真机）；其它输入取消：')" || return $?
  typeset -g JOBS_DEVICE_MODE="$REPLY"
  case "$REPLY" in
    '') hs_prepare_environment || return $? ;;
    device)
      # Reuse discovery/download logic without downloading a simulator system image.
      hs_find_emulator || {
        if (( HS_CAN_BOOTSTRAP )); then hs_install_clt || return $?;
        else hs_preparation_prompt tools || return $?; hs_find_emulator || return $?; fi
      }
      ;;
    *) return 130 ;;
  esac
  [[ -n "$HS_BIN" ]] || { jobs_error '鸿蒙工具准备未完成。'; return 1; }
  local root="${HS_BIN:h:h}"
  [[ "${root:t}" != tools ]] || root="${root:h}"
  typeset -g JOBS_TOOL_ROOT="$root"
  jobs_harmony_environment || return $?
  [[ "$JOBS_DEVICE_MODE" != device ]] || return 0
  local optional_result=0
  jobs_optional '是否新建并启动一个鸿蒙模拟器' || optional_result=$?
  (( optional_result != 130 )) || return 130
  if (( optional_result == 0 )); then
    hs_query_state || return $?
    (( ${#HS_ROWS[@]} )) || hs_install_image || return $?
    hs_select_image || return $?
    hs_create_and_verify || return $?
  fi
  return 0
}
# 同时核实编译器与运行时的 17 主版本，避免继承旧 JDK 后延迟到构建才失败。
jobs_java_17_ok() {
  local java_home="$1" compiler='' runtime=''
  [[ -x "$java_home/bin/java" && -x "$java_home/bin/javac" ]] || return 1
  compiler="$("$java_home/bin/javac" -version 2>&1)" || return 1
  runtime="$("$java_home/bin/java" -version 2>&1)" || return 1
  [[ "$compiler" == 'javac 17' || "$compiler" == 'javac 17.'* ]] || return 1
  [[ "$runtime" == *'version "17"'* || "$runtime" == *'version "17.'* || "$runtime" == 'openjdk 17 '* || "$runtime" == 'openjdk 17.'* ]]
}
# 发现匹配 SDK 的构建工具并逐项健康检查，仅激活当前进程环境。
jobs_harmony_environment() {
  local root="$JOBS_TOOL_ROOT" node="" ohpm="" hvigor="" item="" java="${JAVA_HOME:-}"
  [[ -x "$root/sdk/default/openharmony/toolchains/hdc" &&
     -d "$root/sdk/default/openharmony/ets" && -d "$root/sdk/default/openharmony/native" ]] || {
    jobs_error "所选工具包缺少 SDK / HDC / ETS / native：$root"; return 1
  }
  for item in "$root/tools/node/bin" "$root/tool/node/bin"; do [[ ! -x "$item/node" ]] || node="$item"; done
  for item in "$root/tools/ohpm/bin" "$root/ohpm/bin"; do [[ ! -x "$item/ohpm" ]] || ohpm="$item"; done
  for item in "$root/tools/hvigor/bin" "$root/hvigor/bin"; do [[ ! -f "$item/hvigorw" && ! -f "$item/hvigor" ]] || hvigor="$item"; done
  [[ -n "$node" && -n "$ohpm" && -n "$hvigor" ]] || { jobs_error '缺少同包 Node / ohpm / Hvigor。'; return 1; }
  if [[ -z "$java" ]]; then
    for item in "$root/jbr/Contents/Home" "$root/jbr" "$root/jre/Contents/Home"; do
      jobs_java_17_ok "$item" && { java="$item"; break; }
    done
    [[ -n "$java" ]] || java="$(/usr/libexec/java_home -v 17 2>/dev/null)"
  fi
  if ! jobs_java_17_ok "$java"; then
    jobs_note "JDK 未就绪（当前候选：${java:-无}）；默认基线需要 JDK 17。"
    jobs_read "$(jobs_prompt_render '回车通过 Homebrew 准备 openjdk@17；或输入已有 JDK 根目录；q 取消：')" || return $?
    case "$REPLY" in
      '')
        local prefix=''
        jobs_source 'openjdk@17' 'https://formulae.brew.sh/formula/openjdk@17' '当前 Homebrew 前缀'
        if ! prefix="$("$JOBS_HOMEBREW_BIN" --prefix openjdk@17 2>/dev/null)" || ! jobs_java_17_ok "$prefix/libexec/openjdk.jdk/Contents/Home"; then
          jobs_brew_via_route jobs_run env HOMEBREW_NO_AUTO_UPDATE=1 "$JOBS_HOMEBREW_BIN" install openjdk@17 || return $?
          prefix="$("$JOBS_HOMEBREW_BIN" --prefix openjdk@17)" || return $?
        fi
        java="$prefix/libexec/openjdk.jdk/Contents/Home"
        ;;
      q|Q) return 130 ;;
      *) java="$(jobs_normalize_path "$REPLY")" || return 1 ;;
    esac
  fi
  jobs_java_17_ok "$java" || { jobs_error "JDK 安装或选择后仍不是健康 JDK 17：$java"; return 1; }
  typeset -g JOBS_JAVA_HOME="$java"
  export TOOL_HOME="$root" DEVECO_SDK_HOME="$root/sdk" HOS_SDK_HOME="$root/sdk" OHOS_SDK_HOME="$root/sdk" OHOS_HOME="$root/sdk"
  export HDC_HOME="$root/sdk/default/openharmony/toolchains" JAVA_HOME="$java"
  export PATH="$node:$ohpm:$hvigor:$HDC_HOME:$JAVA_HOME/bin:$PATH"
  jobs_run "$node/node" --version || return $?
  jobs_run "$ohpm/ohpm" --version || return $?
  jobs_run "$JAVA_HOME/bin/java" -version || return $?
  jobs_run "$JAVA_HOME/bin/javac" -version || return $?
  jobs_run "$HDC_HOME/hdc" -v || return $?
  typeset -g JOBS_HVIGOR_BIN="$hvigor/hvigorw"
  [[ -f "$JOBS_HVIGOR_BIN" ]] || JOBS_HVIGOR_BIN="$hvigor/hvigor"
  typeset -g JOBS_OHPM_BIN="$ohpm/ohpm"
  jobs_note "✔ 鸿蒙构建工具路径已在当前进程激活：$root"
}
# 不启动 SDK 或网络工具的离线盘点，缺失项返回失败而不是伪报已就绪。
jobs_readonly_check() {
  local project="${1:-}" candidate='' root='' missing=0 found=0 item=''
  [[ "$(/usr/bin/uname -s)" == Darwin && "$(/usr/bin/uname -m)" == arm64 ]] || { jobs_note '⚠ 宿主需要原生 Apple Silicon macOS。'; missing=1; }
  for item in brew fvm; do
    candidate="$(command -v "$item" 2>/dev/null)"
    if [[ -n "$candidate" && -x "$candidate" ]]; then
      jobs_note "候选 $item：$candidate（未执行健康检查）"
    else
      jobs_note "⚠ PATH 中缺少 $item；正常运行时再检查标准位置并准备。"
      missing=1
    fi
  done
  if [[ -n "${HARMONY_EMULATOR_BIN:-}" ]]; then
    candidate="$HARMONY_EMULATOR_BIN"
    [[ -x "$candidate" ]] && found=1
  else
    for root in "${DEVECO_STUDIO_HOME:-}" "${TOOL_HOME:-}" /Applications/DevEco-Studio.app "$HOME/Applications/DevEco-Studio.app" "$HOME/Library/Application Support/JobsHarmonySimulator"/clt-*(N); do
      [[ -n "$root" ]] || continue
      for candidate in "$root/Contents/tools/emulator/Emulator" "$root/tools/emulator/Emulator" "$root/emulator/Emulator"; do
        [[ -x "$candidate" ]] || continue
        jobs_note "Emulator 候选：$candidate（未执行或接受许可）"
        found=1
      done
    done
  fi
  (( found )) || { jobs_note '⚠ 未发现所选 DevEco / CLT Emulator；正常运行可准备工具。'; missing=1; }
  if [[ -n "$project" ]]; then
    project="$(jobs_normalize_path "$project")" || return 1
    [[ -f "$project/pubspec.yaml" && -d "$project/lib" ]] || { jobs_error "不是现有 Flutter 工程：$project"; return 1; }
    jobs_note "工程：$project"
    [[ -f "$project/ohos/build-profile.json5" && -f "$project/ohos/oh-package.json5" ]] || { jobs_note '⚠ 缺少完整 ohos/ 平台标记；需本人确认生成或修复。'; missing=1; }
    [[ -x "$project/.fvm/flutter_sdk/bin/flutter" ]] || { jobs_note '⚠ 未发现可用项目 FVM SDK 入口。'; missing=1; }
  fi
  jobs_note '离线盘点结束；SDK 版本能力、JDK、插件、签名和设备连接仍需正常流程验证。'
  return "$missing"
}
# 在平台目录内执行构建工具，保持外层工程工作目录。
jobs_run_in_ohos() (
  cd -- "$PROJECT_ROOT/ohos" || return 1
  jobs_run "$@"
)
# 保留已有平台与签名；缺目录只有精确 YES 才生成，再准备两侧依赖。
jobs_prepare_project() {
  local flutter="$JOBS_SDK_PATH/bin/flutter"
  typeset -g JOBS_PLATFORM_READY=0
  if [[ ! -e "$PROJECT_ROOT/ohos" ]]; then
    jobs_note '工程没有 ohos/；生成平台会修改工程元数据、包名模板与平台文件。'
    jobs_read '精确输入 YES 执行 flutter create --platforms=ohos .；其它输入仅准备环境：' || return $?
    if [[ "$REPLY" == YES ]]; then
      jobs_run "$flutter" create --platforms=ohos . || return $?
    else
      jobs_note '仅完成环境准备，未生成 ohos/，不会解析原生依赖或运行。'
    fi
  fi
  jobs_config runtime "$PROJECT_ROOT" harmony "$JOBS_SDK_REF" "$JOBS_FVM_VERSION" \
    "$JOBS_SDK_COMMIT" "$JOBS_SDK_PATH" "$JOBS_TOOL_ROOT" "$JOBS_JAVA_HOME" || return $?
  jobs_run "$flutter" doctor -v || jobs_note '⚠ doctor 存在未就绪项；其它平台告警可忽略，鸿蒙错误仍须解决。'
  [[ -e "$PROJECT_ROOT/ohos" ]] || return 0
  [[ -d "$PROJECT_ROOT/ohos" && ! -L "$PROJECT_ROOT/ohos" && -f "$PROJECT_ROOT/ohos/build-profile.json5" && -f "$PROJECT_ROOT/ohos/oh-package.json5" ]] || {
    jobs_error '已有 ohos/ 结构不完整；保留原文件，请在 DevEco 修复，不重新生成覆盖。'; return 1
  }
  jobs_command_sdk_platform "$JOBS_SDK_PATH" "$JOBS_SDK_REF" "$flutter" ohos || return $?
  jobs_run "$flutter" pub get || return $?
  jobs_run_in_ohos "$JOBS_OHPM_BIN" install || return $?
  jobs_run_in_ohos "$JOBS_HVIGOR_BIN" --version || { jobs_error 'Hvigor 健康检查失败，请核对工程插件和配套工具版本。'; return 1; }
  JOBS_PLATFORM_READY=1
}
# 设备列表来自当前鸿蒙 SDK，空列表提供重试或创建入口，运行失败原样上报。
jobs_select_and_run() {
  (( JOBS_PLATFORM_READY )) || return 0
  local answer='' devices='' rows='' selected='' i=1
  local -a choices
  jobs_read "$(jobs_prompt_render '回车选择鸿蒙设备并运行；任意非空输入仅完成配置：')" || return $?
  [[ -z "$REPLY" ]] || { jobs_note '工程已配置，按选择暂未运行。'; return 0; }
  while true; do
    devices="$("$JOBS_SDK_PATH/bin/flutter" devices --machine)" || { jobs_error '设备查询失败，请核对 HDC / Flutter SDK；可重新运行入口。'; return 1; }
    rows="$(print -r -- "$devices" | jobs_config devices harmony)" || return $?
    if [[ -z "$rows" ]]; then
      jobs_note '暂无鸿蒙设备。请启动已有模拟器，或连接真机并在设备上允许调试。'
      jobs_read "$(jobs_prompt_render '回车重新加载；s 新建并启动模拟器；q 仅完成配置：')" || return $?
      case "$REPLY" in
        '') continue ;;
        s|S) hs_prepare_environment && hs_select_image && hs_create_and_verify || return $?; continue ;;
        q|Q) jobs_note '工程已配置，尚未在设备运行。'; return 0 ;;
        *) jobs_note '请输入回车、s 或 q。'; continue ;;
      esac
    fi
    choices=("${(@f)rows}")
    i=1
    for selected in "${choices[@]}"; do
      jobs_note "$i、$selected"
      (( i += 1 ))
    done
    jobs_read "$(jobs_prompt_render '鸿蒙设备编号（回车=1；r 重新加载；q 仅配置）：')" || return $?
    answer="${REPLY:-1}"
    case "$answer" in
      r|R) continue ;;
      q|Q) jobs_note '工程已配置，尚未在设备运行。'; return 0 ;;
    esac
    [[ "$answer" == <-> ]] && (( answer >= 1 && answer <= ${#choices[@]} )) || { jobs_note '设备编号无效，请重新选择。'; continue; }
    selected="${choices[$answer]%%$'\t'*}"
    jobs_note "运行目标：$selected；首次签名请在 DevEco 配置，r 热重载，q 停止 Flutter。"
    # run 需要真实终端处理热重载，不接管它的 stdin / stdout。
    if [[ -n "${JOBS_LOG_DIR:-}" && -x /usr/bin/script ]]; then
      /usr/bin/script -q "$JOBS_LOG_DIR/run.typescript" "$PROJECT_ROOT/.jobs-flutter/flutter" run -d "$selected"
    else
      "$PROJECT_ROOT/.jobs-flutter/flutter" run -d "$selected"
    fi
    local result=$?
    jobs_note "Flutter 运行会话结束，退出码：$result；交互记录：${JOBS_LOG_DIR:-终端}/run.typescript"
    return "$result"
  done
}
# 按依赖顺序准备项目工具与 SDK，最终状态区分仅配置和实际运行。
jobs_workflow() {
  jobs_choose_project "${1:-}" || return $?
  jobs_python_mark_confirmed
  jobs_python_ensure 3.11 python@3.13 || return $?
  jobs_choose_sdk || return $?
  jobs_ensure_fvm || return $?
  jobs_prepare_harmony || return $?
  jobs_setup_sdk || return $?
  jobs_prepare_project || return $?
  jobs_select_and_run || return $?
  jobs_note "✔ 工程环境已保存：$PROJECT_ROOT/.jobs-flutter/flutter"
  jobs_note '后续可用 .jobs-flutter/flutter devices / run / build hap --debug；能否安装由实际签名和设备结果决定。'
}
