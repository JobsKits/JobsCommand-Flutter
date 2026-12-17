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
      output = ""; inURL = 0
      for (idx = 1; idx <= length(visible) + 1; idx++) {
        if (idx in urlStyles) {
          token = urlStyles[idx]; output = output token; urlTrack(token)
          if (inURL) output = output esc "[32;4m"
        }
        if (idx > length(visible)) break
        if (idx in urlStarts) { output = output esc "[32;4m"; inURL = 1 }
        output = output substr(visible, idx, 1)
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
      output = ""; inURL = 0
      for (idx = 1; idx <= length(visible) + 1; idx++) {
        if (idx in urlStyles) {
          token = urlStyles[idx]; output = output token; urlTrack(token)
          if (inURL) output = output esc "[32;4m"
        }
        if (idx > length(visible)) break
        if (idx in urlStarts) { output = output esc "[32;4m"; inURL = 1 }
        output = output substr(visible, idx, 1)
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
JOBS_OFFICIAL_REPO='https://github.com/flutter/flutter.git'
JOBS_HARMONY_REPO='https://gitcode.com/CPF-Flutter/flutter_flutter.git'
JOBS_HARMONY_REF='3.35.7+ohos-1.0.5'

# 输出工作流进度并保持机器结果流独立。
jobs_note() { jobs_prompt_output print -r -- "$*"; [[ -z "${LOG_FILE:-}" ]] || print -r -- "$*" >> "$LOG_FILE"; return 0; }
# 报告工作流失败并保留可定位的原错误。
jobs_error() { jobs_note "✖ $*" >&2; return 1; }
# 读取必要自由文本，输入结束时停止当前流程。
jobs_read() {
  jobs_prompt_output --question print -u2 -n -r -- "$1"
  IFS= read -r REPLY || { jobs_error '输入结束，已取消。'; return 130; }
}
# 可选维护明确选择才执行，空输入保持跳过。
jobs_optional() {
  jobs_read "$(jobs_prompt_render "$1（回车跳过；任意非空输入执行）：")" || return 130
  [[ -n "$REPLY" ]]
}
# 按显式路径解析规范目录，不固化开发机仓库位置。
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
# 选择本次 SDK 获取模式，取消不改变现有绑定。
jobs_choose_install_mode() {
  typeset -g JOBS_INSTALL_MODE=fvm
  typeset -g +x JOBS_GLOBAL_AUTHORIZED=0
  jobs_note 'Flutter SDK 默认由 FVM 管理，只绑定所选工程，不向 Shell 配置写 Flutter PATH。'
  jobs_note '如需让它成为当前用户所有终端的默认 Flutter，请精确输入大写 YES。'
  jobs_note 'YES 将使用 FVM global 并写入 ~/.zprofile；这会影响该用户的全局 Flutter。'
  jobs_read "$(jobs_prompt_render '安装方式（YES=全局；回车或其它任何输入=项目 FVM）：')" || return $?
  if [[ "$REPLY" == YES ]]; then
    JOBS_INSTALL_MODE=global
    JOBS_GLOBAL_AUTHORIZED=1
  fi
}
# 从可验证目录选择工程，避免把控制行作为路径。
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
      for component in .fvm .jobs-flutter .vscode .gitignore .fvmrc; do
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
# 读取当前工程声明的工具配置，保留未声明状态。
jobs_config() { "$JOBS_PYTHON_BIN" "$SCRIPT_DIR/Scripts/project_config.py/project_config.py" "$@"; }
# 选择当前工程所需 SDK，父级选择改变时重建候选。
jobs_choose_sdk() {
  local current="" old_family=official old_ref="" choice="" default_ref=""
  current="$(jobs_config current "$PROJECT_ROOT")" || return 1
  old_family="${current%%$'\n'*}"
  [[ "$current" != *$'\n'* ]] || old_ref="${current#*$'\n'}"
  jobs_note 'SDK 类型：1 官方 Flutter（iOS / Android / macOS / Web）；2 Flutter 鸿蒙适配版。'
  while true; do
    if [[ "$old_family" == unknown ]]; then
      jobs_read '已有 SDK 来源无法自动沿用，必须输入 1 或 2 明确切换（Ctrl+C 取消）：' || return $?
    else
      jobs_read "$(jobs_prompt_render "选择（回车保留 ${old_family}）：")" || return $?
    fi
    choice="$REPLY"
    case "$choice" in
      '') [[ "$old_family" != unknown ]] || continue; JOBS_SDK_FAMILY="$old_family"; break ;;
      1) JOBS_SDK_FAMILY=official; break ;;
      2) JOBS_SDK_FAMILY=harmony; break ;;
      *) jobs_note '请输入 1 或 2。' ;;
    esac
  done
  if [[ "$JOBS_SDK_FAMILY" == harmony ]]; then
    JOBS_SDK_REPO="$JOBS_HARMONY_REPO"
    default_ref="$JOBS_HARMONY_REF"
  else
    JOBS_SDK_REPO="$JOBS_OFFICIAL_REPO"
    default_ref=stable
  fi
  [[ "$old_family" != "$JOBS_SDK_FAMILY" || -z "$old_ref" ]] || default_ref="$old_ref"
  jobs_note "来源：$JOBS_SDK_REPO"
  while true; do
    jobs_read "$(jobs_prompt_render "版本 / tag / 分支（回车=${default_ref}）：")" || return $?
    JOBS_SDK_REF="${REPLY:-$default_ref}"
    if [[ "$JOBS_SDK_REF" =~ '^[a-zA-Z0-9][a-zA-Z0-9._+-]*$' && "$JOBS_SDK_REF" != *..* ]]; then break; fi
    jobs_note '版本只接受英文字母、数字、点、下划线、加减号，不能包含连续点。'
  done
  if [[ "$JOBS_SDK_FAMILY" == harmony ]]; then
    jobs_note '鸿蒙版本将核对远端 ref 和 commit，使用 FVM 官方支持的 custom_ SDK 方式管理。'
  fi
}
# 仅所选工程需要 FVM 时准备并复检当前管理器。
jobs_ensure_fvm() {
  typeset -g JOBS_FVM_BIN="$(command -v fvm 2>/dev/null)"
  if [[ -z "$JOBS_FVM_BIN" ]]; then
    jobs_note '缺少 FVM，将通过官方文档列出的 btwld/fvm tap 安装独立 FVM。'
    jobs_read "$(jobs_prompt_render '回车安装 FVM；任意非空输入取消：')" || return $?
    [[ -z "$REPLY" ]] || return 130
    HOMEBREW_NO_AUTO_UPDATE=1 jobs_brew_via_route "$JOBS_HOMEBREW_BIN" install btwld/fvm/fvm || return $?
    rehash
    JOBS_FVM_BIN="$(command -v fvm)" || return 1
  fi
  jobs_command_fvm_runtime "$JOBS_FVM_BIN" || return $?
  "$JOBS_FVM_BIN" --version || return $?
  local help_text=""
  help_text="$("$JOBS_FVM_BIN" use --help)" || return $?
  [[ "$help_text" == *--skip-pub-get* && "$help_text" == *--skip-setup* ]] || {
    jobs_error 'FVM 版本过旧；请按 README 升级到支持项目配置的 FVM 3/4 后重试。'; return 1
  }
}
# 执行当前 SDK 仓库所需 Git 操作并传播原失败码。
jobs_git() { GIT_TERMINAL_PROMPT=0 /usr/bin/git -c http.lowSpeedLimit=1024 -c http.lowSpeedTime=60 "$@"; }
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
  jobs_git clone --no-checkout "$JOBS_SDK_REPO" "$stage/sdk" || return $?
  jobs_git -C "$stage/sdk" checkout --detach "$JOBS_SDK_COMMIT" || return $?
  [[ -x "$stage/sdk/bin/flutter" ]] || { jobs_error '下载内容缺少 Flutter 入口。'; return 1; }
  # Atomic, no-clobber publication. Never merge into an existing SDK directory.
  "$JOBS_PYTHON_BIN" - "$stage/sdk" "$target" <<'PY'
import os, sys
if os.path.lexists(sys.argv[2]):
    raise SystemExit('SDK 目标已被其它进程创建，请重试')
os.rename(sys.argv[1], sys.argv[2])
PY
)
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
  if [[ "$JOBS_SDK_FAMILY" == harmony ]]; then jobs_resolve_harmony_commit || return $?; fi
  jobs_note "将下载 / 复用 $JOBS_SDK_FAMILY：$JOBS_SDK_REF；模式：$JOBS_INSTALL_MODE"
  jobs_note "FVM 缓存：$JOBS_FVM_CACHE；工程：$PROJECT_ROOT"
  jobs_read "$(jobs_prompt_render '回车确认本次 SDK 准备；任意非空输入取消：')" || return $?
  [[ -z "$REPLY" ]] || return 130
  jobs_config fvm "$PROJECT_ROOT" "$JOBS_FVM_CACHE" "$JOBS_SDK_REPO" || return $?
  # Explicit environment agrees with project config, overriding inherited FVM globals.
  export FVM_CACHE_PATH="$JOBS_FVM_CACHE" FVM_FLUTTER_URL="$JOBS_SDK_REPO" FVM_USE_GIT_CACHE=false
  if [[ "$JOBS_SDK_FAMILY" == harmony ]]; then
    jobs_prepare_harmony_source || return $?
  fi
  local -a pin=()
  [[ "$JOBS_SDK_FAMILY" != official || ( "$JOBS_SDK_REF" != stable && "$JOBS_SDK_REF" != beta ) ]] || pin=(--pin)
  # use installs missing versions itself. Installing stable first would duplicate the pinned SDK.
  if [[ "$JOBS_SDK_FAMILY" == official ]]; then
    JOBS_SDK_GIT_REF="refs/tags/$JOBS_SDK_REF"
    case "$JOBS_SDK_REF" in stable|beta|main|master|dev) JOBS_SDK_GIT_REF="refs/heads/$JOBS_SDK_REF" ;; esac
    jobs_command_sdk_git 'FVM SDK 源码获取与项目绑定' '' "$JOBS_SDK_REF" "$JOBS_FVM_BIN" use "$JOBS_FVM_VERSION" --skip-setup --skip-pub-get "${pin[@]}" || return $?
  else
    "$JOBS_FVM_BIN" use "$JOBS_FVM_VERSION" --skip-setup --skip-pub-get "${pin[@]}" || return $?
  fi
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
  if [[ "$JOBS_INSTALL_MODE" == global ]]; then jobs_enable_global || return $?; fi
}
# 失败时恢复本次操作前的工程 SDK 绑定。
jobs_restore_binding() {
  jobs_config binding-restore "$PROJECT_ROOT" "$JOBS_BINDING_BACKUP" || return 1
  jobs_note '已恢复本次操作前的 .fvmrc、FVM 元数据和 SDK 链接；下载缓存及备份保留。'
}
# 校验新 SDK 后完成工程绑定并记录恢复依据。
jobs_finish_binding() {
  local result="$1"
  if (( result != 0 )) && ! jobs_restore_binding; then
    jobs_note "⚠ 自动恢复失败，完整恢复快照已保留：$JOBS_BINDING_BACKUP"
    return "$result"
  fi
  rm -rf -- "$JOBS_BINDING_BACKUP"
  return "$result"
}
# 按选择准备工程 SDK，失败不进入后续构建。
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
# 仅明确选择全局作用域时更新全局 SDK 配置。
jobs_enable_global() {
  [[ "${JOBS_GLOBAL_AUTHORIZED:-0}" == 1 && "$JOBS_INSTALL_MODE" == global ]] || {
    jobs_error '缺少精确 YES 的全局安装授权。'; return 1
  }
  "$JOBS_FVM_BIN" global "$JOBS_FVM_VERSION" || return $?
  jobs_config profile "$HOME/.zprofile" "$JOBS_FVM_CACHE/default" || return $?
  jobs_note '✔ 已配置当前用户全局 Flutter；新登录终端生效。鸿蒙构建环境仍按工程加载。'
}
# 准备所选鸿蒙工程的必要工具和 SDK。
jobs_prepare_harmony() {
  emulate -L zsh
  setopt PIPE_FAIL NO_NOMATCH
  source "$SCRIPT_DIR/Scripts/vendor/CreateHarmonySimulator.zsh" || return $?
  hs_show_intro
  hs_check_host || return $?
  hs_initialize_log || return $?
  jobs_read "$(jobs_prompt_render '鸿蒙工具：回车准备工具及镜像；输入 device 仅准备工具（使用真机）；其它输入取消：')" || return $?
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
# 检查鸿蒙工程运行前提，保留用户既有环境选择。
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
      [[ ! -x "$item/bin/java" ]] || { java="$item"; break; }
    done
    [[ -n "$java" ]] || java="$(/usr/libexec/java_home -v 17 2>/dev/null)"
  fi
  while [[ ! -x "$java/bin/java" || ! -x "$java/bin/javac" ]]; do
    jobs_note '该 CLT 不一定附带 JDK。请安装匹配所选 SDK 的 JDK（当前默认组合建议 17），不自动改全局 Java。'
    jobs_read '输入 JAVA_HOME 目录（不能为空；Ctrl+C 取消）：' || return $?
    java="$(jobs_normalize_path "$REPLY")" || java=""
  done
  typeset -g JOBS_JAVA_HOME="$java"
  export TOOL_HOME="$root" DEVECO_SDK_HOME="$root/sdk" HOS_SDK_HOME="$root/sdk" OHOS_SDK_HOME="$root/sdk"
  export HDC_HOME="$root/sdk/default/openharmony/toolchains" JAVA_HOME="$java"
  export PATH="$node:$ohpm:$hvigor:$HDC_HOME:$JAVA_HOME/bin:$PATH"
  "$node/node" --version || return $?
  "$ohpm/ohpm" --version || return $?
  "$JAVA_HOME/bin/java" -version || return $?
  "$JAVA_HOME/bin/javac" -version || return $?
  "$HDC_HOME/hdc" -v || return $?
  jobs_note "✔ 鸿蒙构建工具路径已在当前进程激活：$root"
}
# 按当前项目实际配置准备依赖和可运行入口。
jobs_prepare_project() {
  local flutter="$JOBS_SDK_PATH/bin/flutter" answer="" platform="" result=0
  if [[ "$JOBS_SDK_FAMILY" == harmony && ! -d "$PROJECT_ROOT/ohos" ]]; then
    jobs_note '工程没有 ohos/。生成平台目录会修改工程；已有签名、包名和插件适配需在 DevEco 中核对。'
    jobs_read '输入 YES 执行 flutter create --platforms=ohos .；其它输入保留原工程：' || return $?
    if [[ "$REPLY" == YES ]]; then
      "$flutter" create --platforms=ohos . || return $?
    else
      jobs_note '尚未生成 ohos/，本次仅完成环境准备；暂不能运行鸿蒙应用。'
    fi
  fi
  if [[ "$JOBS_SDK_FAMILY" == official ]]; then
    jobs_read "$(jobs_prompt_render '预缓存目标（回车跳过；ios / android / macos / web）：')" || return $?
    platform="$REPLY"
    case "$platform" in
      '') ;;
      ios|android|macos|web) jobs_command_sdk_platform "$JOBS_SDK_PATH" "$JOBS_SDK_REF" "$flutter" "$platform" || return $? ;;
      *) jobs_error '预缓存目标无效。'; return 1 ;;
    esac
  fi
  jobs_config runtime "$PROJECT_ROOT" "$JOBS_SDK_FAMILY" "$JOBS_SDK_REF" "$JOBS_FVM_VERSION" \
    "$JOBS_SDK_COMMIT" "$JOBS_SDK_PATH" "${JOBS_TOOL_ROOT:-}" "${JOBS_JAVA_HOME:-}" || return $?
  if [[ "$JOBS_SDK_FAMILY" == harmony && -d "$PROJECT_ROOT/ohos" ]]; then
    jobs_command_sdk_platform "$JOBS_SDK_PATH" "$JOBS_SDK_REF" "$flutter" ohos || return $?
  fi
  "$flutter" doctor -v || jobs_note '⚠ doctor 报告了未就绪项，请按输出处理；不等同于构建成功。'
  "$flutter" pub get || return $?
  if [[ "$JOBS_SDK_FAMILY" == harmony && ! -d "$PROJECT_ROOT/ohos" ]]; then return 0; fi
  jobs_optional '是否选择已连接设备并运行 Flutter 工程' || { result=$?; (( result == 1 )) && return 0; return "$result"; }
  local devices="" rows="" selected="" i=1
  local -a choices=()
  while true; do
    devices="$("$flutter" devices --machine)" || return $?
    rows="$(print -r -- "$devices" | jobs_config devices "$JOBS_SDK_FAMILY")" || return $?
    choices=()
    [[ -z "$rows" ]] || choices=("${(@f)rows}")
    (( ${#choices[@]} )) || jobs_note '暂无符合目标平台的设备；可先启动模拟器或连接已授权真机。'
    i=1
    for selected in "${choices[@]}"; do jobs_note "$i、$selected"; (( i += 1 )); done
    jobs_note 'R、刷新设备'
    jobs_read "$(jobs_prompt_render '设备编号（回车=1，Q 取消）：')" || return $?
    answer="${REPLY:-1}"
    case "$answer" in
      [rR]) continue ;;
      [qQ]) return 130 ;;
    esac
    [[ "$answer" == <-> ]] && (( answer >= 1 && answer <= ${#choices[@]} )) || { jobs_error '设备编号无效。'; return 1; }
    selected="${choices[$answer]%%$'\t'*}"
    break
  done
  "$PROJECT_ROOT/.jobs-flutter/flutter" run -d "$selected"
}
# 按已选用途串联工程准备与运行，取消立即停止。
jobs_workflow() {
  jobs_choose_install_mode || return $?
  jobs_choose_project "${1:-}" || return $?
  jobs_flutterrun_python_preflight confirmed || return $?
  jobs_choose_sdk || return $?
  jobs_ensure_fvm || return $?
  if [[ "$JOBS_SDK_FAMILY" == harmony ]]; then jobs_prepare_harmony || return $?; fi
  jobs_setup_sdk || return $?
  jobs_prepare_project || return $?
  jobs_note "✔ 配置流程完成。工程命令入口：$PROJECT_ROOT/.jobs-flutter/flutter"
  jobs_note '可执行：.jobs-flutter/flutter doctor -v / devices / run；构建与签名是否就绪以实际输出为准。'
}
