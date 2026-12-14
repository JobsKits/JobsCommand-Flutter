# frozen_string_literal: true
# 隔离夹具验证新模拟器入口；不下载、安装或启动真实工具。
# JOBS_TERMINAL_STYLE_GUARD_V1_BEGIN
if $PROGRAM_NAME == __FILE__
  # 直接运行时由 fork 父进程保护配色；子进程继续原文件，不重放 Ruby 参数和预载模块。
  def jobs_terminal_style_bootstrap_v1
    return unless $PROGRAM_NAME == __FILE__
    plain = lambda do
      ENV.update('PLAIN_OUTPUT' => '1', 'NO_COLOR' => '1', 'FORCE_COLOR' => '0',
                 'CLICOLOR' => '0', 'ANSI_COLORS_DISABLED' => '1', 'npm_config_color' => 'false')
    end
    notify = lambda do |message|
      encoding = $stderr.external_encoding || Encoding::UTF_8
      $stderr.write((message + "\n").encode(encoding, invalid: :replace, undef: :replace))
    end
    return unless $stdin.tty? && $stdout.tty?
    return if ENV.key?('NO_COLOR') || ENV['PLAIN_OUTPUT'] == '1' ||
              ENV['IS_SOURCETREE_RUNTIME'] == '1' ||
              ENV.keys.any? { |key| key.match?(/\A(?:SOURCETREE|SOURCE_TREE)/i) }
    return if ['', 'dumb'].include?(ENV.fetch('TERM', ''))
    if File::ALT_SEPARATOR == '\\' || !Process.respond_to?(:fork) ||
       Thread.list.length > 1 || ENV['TMUX'] || ENV['STY']
      plain.call
      return
    end
    tty_name = IO.popen(['tty'], err: File::NULL, &:read).strip
    groups = IO.popen(['ps', '-o', 'pgid=', '-o', 'tpgid=', '-p', Process.pid.to_s], err: File::NULL, &:read).split
    unless tty_name.match?(%r{\A/dev/[A-Za-z0-9_./-]+\z}) && groups.length == 2 &&
           groups.all? { |group| group.match?(/\A\d+\z/) } && groups[0].to_i > 0 && groups[0] == groups[1]
      plain.call
      return
    end
    owner = ENV['JOBS_TERMINAL_STYLE_OWNER']
    if ENV['JOBS_TERMINAL_STYLE_TTY'] == tty_name && owner && owner.match?(/\A\d+\z/)
      begin
        Process.kill(0, owner.to_i)
        return
      rescue Errno::ESRCH, Errno::EPERM
      end
    end
    require 'io/console'
    require 'tmpdir'
    if Thread.list.length > 1
      plain.call
      return
    end
    tty = File.open('/dev/tty', 'r+')
    tty.binmode
    tty.sync = true
    keys = ['10', '11', '12'] + (0..15).map { |index| "4;#{index}" }
    palette = %w[000000 ff5f56 5fd787 ffd75f 5fafff d787ff 5fd7ff eeeeee
                 9e9e9e ff8787 87ffaf ffff87 87bfff ffafff afffff ffffff]
    targets = { '10' => 'ffffff', '11' => '000000', '12' => 'ffffff' }
    palette.each_with_index { |color, index| targets["4;#{index}"] = color }
    query = lambda do |key|
      tty.write("\e]#{key};?\a")
      bytes = ''.b
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 0.3
      loop do
        remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        return nil if remaining <= 0 || !IO.select([tty], nil, nil, remaining)
        piece = tty.read_nonblock(256, exception: false)
        next if piece == :wait_readable
        return nil unless piece && !piece.empty?
        bytes << piece
        return nil if bytes.bytesize > 256 || !bytes.start_with?("\e".b)
        break if bytes.end_with?("\a".b) || bytes.end_with?("\e\\".b)
      end
      match = bytes.match(/\A\e\]#{Regexp.escape(key)};rgb:([0-9a-fA-F]{1,4})\/([0-9a-fA-F]{1,4})\/([0-9a-fA-F]{1,4})(?:\a|\e\\)\z/n)
      return nil unless match
      components = match.captures.map { |hex| (hex.to_i(16) * 65535.0 / (16**hex.length - 1)).round }
      { raw: bytes, rgb: components }
    rescue IOError, SystemCallError
      nil
    end
    snapshot = lambda do
      values = {}
      tty.raw(min: 0, time: 0, intr: true) do
        keys.each do |key|
          value = query.call(key)
          return nil unless value
          values[key] = value
        end
      end
      values
    rescue IOError, SystemCallError, ArgumentError
      nil
    end
    original = snapshot.call
    unless original
      notify.call('终端不支持完整配色保存，或启动时收到其它输入；保留原配色并使用纯文本。')
      tty.close
      plain.call
      return
    end
    directory = Dir.mktmpdir('jobs-terminal-style-')
    recovery = File.join(directory, 'restore.sh')
    original_bytes = keys.map { |key| original.fetch(key).fetch(:raw) }.join
    recovery_source = "#!/bin/sh\n" \
      "[ -t 0 ] && [ \"$(tty)\" = '#{tty_name}' ] || { printf '请在原终端运行恢复入口。\\n' >&2; exit 1; }\n" \
      "printf '本操作会覆盖此终端当前配色。确认恢复脚本启动前的配色，请输入 YES：' >&2\n" \
      "IFS= read -r jobs_restore_choice\n[ \"$jobs_restore_choice\" = YES ] || exit 1\n" \
      "printf '%s\\033[0m' '#{original_bytes}' > /dev/tty\n"
    File.open(recovery, File::WRONLY | File::CREAT | File::EXCL, 0o600) do |file|
      file.binmode
      file.write(recovery_source.b)
    end
    notify.call("本次终端临时使用黑底白字；强退后恢复入口：sh \"#{recovery}\"")
    changed = false
    applied = nil
    # 比较仍生效的本轮颜色，只恢复未被用户另行修改的项。
    cleanup = lambda do
      current = applied && snapshot.call
      unless current
        notify.call("终端配色未能安全自动恢复；确认覆盖当前配色后可运行：sh \"#{recovery}\"")
        return false
      end
      conflicts = []
      restore_bytes = ''.b
      keys.each do |key|
        if current.fetch(key).fetch(:rgb) == applied.fetch(key).fetch(:rgb)
          restore_bytes << original.fetch(key).fetch(:raw)
        else
          conflicts << key
        end
      end
      tty.write(restore_bytes + "\e[0m".b)
      if conflicts.empty?
        File.unlink(recovery)
        Dir.rmdir(directory)
        true
      else
        notify.call("检测到运行期间的配色变更，已保留这些项：#{conflicts.join(' ')}")
        notify.call("确认要覆盖后续改色时才使用恢复入口：sh \"#{recovery}\"")
        false
      end
    rescue IOError, SystemCallError
      notify.call("终端配色未能安全自动恢复；确认覆盖当前配色后可运行：sh \"#{recovery}\"")
      false
    end
    child_pid = nil
    guardian = false
    interrupted = nil
    previous_signals = {}
    %w[INT TERM HUP].each do |name|
      previous_signals[name] = Signal.trap(name) do
        interrupted = name
        if child_pid && name != 'INT'
          begin
            Process.kill(name, child_pid)
          rescue Errno::ESRCH
          end
        end
      end
    end
    begin
      changed = true
      tty.write(targets.map { |key, color| "\e]#{key};##{color}\a" }.join + "\e[0m")
      applied = snapshot.call
      unless applied
        notify.call('无法核实本次临时配色，已停止启动业务。')
        raise SystemExit, 1
      end
      desired = targets.all? do |key, hex|
        rgb = hex.scan(/../).map { |component| component.to_i(16) * 257 }
        applied.fetch(key).fetch(:rgb).zip(rgb).all? { |actual, expected| (actual - expected).abs <= 255 }
      end
      unless desired
        notify.call('终端未接受本次配色，恢复后使用纯文本。')
        restored = cleanup.call
        changed = false
        raise SystemExit, 1 unless restored
        plain.call
        return
      end
      if interrupted
        raise SystemExit, 128 + Signal.list.fetch(interrupted)
      end
      if Thread.list.length > 1
        restored = cleanup.call
        changed = false
        raise SystemExit, 1 unless restored
        plain.call
        return
      end
      $stdout.flush
      $stderr.flush
      begin
        child_pid = Process.fork
      rescue NotImplementedError, SystemCallError
        restored = cleanup.call
        changed = false
        raise SystemExit, 1 unless restored
        plain.call
        return
      end
      unless child_pid
        changed = false
        ENV['JOBS_TERMINAL_STYLE_TTY'] = tty_name
        ENV['JOBS_TERMINAL_STYLE_OWNER'] = Process.ppid.to_s
        raise SystemExit, 128 + Signal.list.fetch(interrupted) if interrupted
        return
      end
      guardian = true
      result = nil
      loop do
        begin
          _, result = Process.wait2(child_pid)
          break
        rescue Interrupt, Errno::EINTR
        end
      end
      status_code = result.exitstatus || 128 + result.termsig
      %w[INT TERM HUP].each { |name| Signal.trap(name, 'IGNORE') }
      restored = cleanup.call
      changed = false
      status_code = 1 if !restored && status_code.zero?
      tty.close
      Process.exit!(status_code)
    ensure
      if changed
        %w[INT TERM HUP].each { |name| Signal.trap(name, 'IGNORE') }
        cleanup.call
      end
      previous_signals.each { |name, handler| Signal.trap(name, handler) } unless guardian
      tty.close unless tty.closed?
    end
  rescue IOError, SystemCallError, LoadError => error
    if guardian
      notify.call("终端保护监督进程异常：#{error.message}")
      Process.exit!(1)
    end
    raise SystemExit, 1 if changed
    notify.call("终端保护不可用，使用纯文本：#{error.message}")
    plain.call
  end
  jobs_terminal_style_bootstrap_v1

end
# JOBS_TERMINAL_STYLE_GUARD_V1_END

require 'minitest/autorun'
require 'open3'
require 'tmpdir'
require 'fileutils'
require 'json'
require 'shellwords'

class SimulatorEntriesTests < Minitest::Test
  ROOT = File.expand_path('..', File.expand_path('..', __dir__))
  RUN = File.join(ROOT, '【MacOS】☀️双击运行Flutter项目（鸿蒙模拟器）.command')
  ENTRY = File.join(RUN, File.basename(RUN))
  OPEN = File.join(ROOT, '【MacOS】📱双击打开已实例化的鸿蒙模拟器.command')

  def setup
    @temporary = Dir.mktmpdir('Jobs simulator 中文 ')
    @library = File.join(@temporary, 'EntryLibrary.zsh')
    File.write(@library, File.read(ENTRY).sub(/main "\$@"\s*\z/, ''))
  end
  def teardown
    FileUtils.remove_entry(@temporary)
  end
  def shell(body, *args)
    Open3.capture3('/bin/zsh', '-c', 'source "$1"; shift; ' + body, 'test', @library, *args)
  end
  def test_filters_physical_android_and_unsupported_devices
    data = [{id:'harmony-1',name:'鸿蒙模拟器',targetPlatform:'ohos-arm64',emulator:true},
      {id:'physical',targetPlatform:'ohos-arm64',emulator:false},
      {id:'android',targetPlatform:'android-arm64',emulator:true},
      {id:'unsupported',targetPlatform:'ohos-arm64',emulator:true,isSupported:false}]
    file=File.join(@temporary,'devices.json');File.write(file,JSON.generate(data))
    out,err,status=shell('jobs_harmony_device_rows "$1"',file)
    assert status.success?,err
    assert_equal "harmony-1\t鸿蒙模拟器 — 鸿蒙模拟器\n",out
  end
  def test_bad_or_duplicate_device_identifiers_stop
    ['', '-option', "bad\tid"].each do |id|
      file=File.join(@temporary,'devices.json')
      File.write(file,JSON.generate([{id:id,targetPlatform:'ohos',emulator:true}]))
      _,_,status=shell('jobs_harmony_device_rows "$1"',file)
      refute status.success?
    end
    file=File.join(@temporary,'devices.json')
    File.write(file,JSON.generate(Array.new(2){{id:'same',targetPlatform:'ohos',emulator:true}}))
    _,_,status=shell('jobs_harmony_device_rows "$1"',file)
    refute status.success?
  end
  def test_empty_devices_are_empty_not_a_silent_fallback
    file=File.join(@temporary,'devices.json');File.write(file,'[]')
    out,err,status=shell('jobs_harmony_device_rows "$1"',file)
    assert status.success?,err
    assert_equal "\n",out
  end
  def test_copy_and_rename_keep_project_check_independent_of_working_directory
    copy=File.join(@temporary,'复制 包 (renamed)');FileUtils.cp_r(RUN,copy)
    project=File.join(@temporary,'项目 root');FileUtils.mkdir_p([File.join(project,'lib'),File.join(project,'ohos')])
    File.write(File.join(project,'pubspec.yaml'),"name: fixture\ndependencies:\n  flutter:\n    sdk: flutter\n")
    %w[build-profile.json5 oh-package.json5].each{|f|File.write(File.join(project,'ohos',f),'{}')}
    output,status=Open3.capture2e('/bin/zsh',File.join(copy,File.basename(RUN)),'--check','--project',project,chdir:'/tmp')
    assert status.success?,output
    assert_includes output,'工程清单检查通过'
    refute File.exist?(File.join(project,'pubspec.lock'))
  end
  def test_missing_fvm_binding_does_not_use_global_sdk
    project=File.join(@temporary,'project');FileUtils.mkdir_p(project);File.write(File.join(project,'.fvmrc'),'{}')
    output,status=Open3.capture2e('/bin/zsh','-c','source "$1"; PROJECT_ROOT="$2"; choose_flutter_sdk','test',File.join(RUN,'【MacOS】FlutterHarmonyTools.zsh/【MacOS】FlutterHarmonyTools.zsh'),project)
    refute status.success?
    assert_includes output,'FVM'
  end
  def test_refresh_requeries_instances_and_starts_only_the_new_selection
    output,status=Open3.capture2e('/bin/zsh','-c',<<~'ZSH','test',File.join(OPEN,'【MacOS】HarmonySimulator.zsh/【MacOS】HarmonySimulator.zsh'))
      source "$1"
      HS_NAMES=('Old Phone')
      jobs_fzf_pick() {
        if [[ "$2" == confirm-root ]]; then return 0; fi
        [[ "$4" == '刷新设备' ]] || return 99
        case "$3" in
          'Old Phone') JOBS_FZF_SELECTED='刷新设备' ;;
          'New Phone') JOBS_FZF_SELECTED='New Phone' ;;
          *) return 99 ;;
        esac
      }
      hs_query_output() { [[ "$*" == '-list -details' ]] || return 99; print '[]'; }
      hs_json() { print -r -- 'New Phone'; }
      hs_prepare_environment() { print BAD_INITIALIZE; return 9; }
      hs_review_licenses() { return 0; }
      jobs_harmony_start_backend() { print -r -- "START:$1"; }
      jobs_harmony_select_and_start 0
    ZSH
    assert status.success?,output
    assert_includes output,'START:New Phone'
    refute_includes output,'START:Old Phone'
    refute_includes output,'BAD_INITIALIZE'
  end
  def test_open_empty_list_allows_refresh_without_creating
    output,status=Open3.capture2e('/bin/zsh','-c',<<~'ZSH','test',File.join(OPEN,'【MacOS】HarmonySimulator.zsh/【MacOS】HarmonySimulator.zsh'))
      source "$1"
      HS_NAMES=()
      jobs_fzf_pick() { print -r -- "$3"; (( $# == 3 )) || return 99; return 130; }
      hs_prepare_environment() { print BAD_INITIALIZE; }
      jobs_harmony_start_backend() { print BAD_START; }
      jobs_harmony_select_and_start 0
    ZSH
    assert_equal 130,status.exitstatus,output
    refute_includes output,'BAD'
    assert_includes output,'刷新设备'
  end
  def test_cancel_prevents_start_and_creation
    output,status=Open3.capture2e('/bin/zsh','-c','source "$1"; HS_NAMES=(Existing); jobs_fzf_pick(){return 130;}; jobs_harmony_start_backend(){print BAD;}; jobs_harmony_select_and_start 1','test',File.join(OPEN,'【MacOS】HarmonySimulator.zsh/【MacOS】HarmonySimulator.zsh'))
    assert_equal 130,status.exitstatus
    refute_includes output,'BAD'
  end
  def test_missing_instance_initializes_then_starts_exact_name
    output,status=Open3.capture2e('/bin/zsh','-c',<<~'ZSH','test',File.join(OPEN,'【MacOS】HarmonySimulator.zsh/【MacOS】HarmonySimulator.zsh'))
      source "$1"
      HS_NAMES=()
      jobs_fzf_pick() {
        if [[ "$2" == confirm-root ]]; then return 99; fi
        [[ "$3" == '刷新设备' && "$4" == '➕ 初始化新的鸿蒙模拟器' ]] || return 99
        JOBS_FZF_SELECTED="$4"
      }
      hs_prepare_environment() { print PREPARE; }
      hs_select_image() { HS_NAME=NewPhone; }
      hs_create_and_verify() { print CREATE; }
      hs_query_output() { print '[]'; }
      hs_json() { print NewPhone; }
      hs_review_licenses() { return 0; }
      jobs_harmony_start_backend() { print -r -- "START:$1"; }
      jobs_harmony_select_and_start 1
    ZSH
    assert status.success?,output
    assert_equal "PREPARE\nCREATE\nSTART:NewPhone\n",output
  end
  # 裁掉独立脚本的 main 调用，隔离主目录和 SDK，仅读取业务函数。
  def simulator_fixture(entry, body, input = '')
    source = File.read(entry)
    if entry.end_with?('.command')
      raise "缺少入口 #{entry}" unless source.sub!(/\nmain "\$@"\s*\z/, "\n")
    end
    File.write(@library, source)
    env = {'NO_COLOR'=>'1', 'HOME'=>@temporary, 'ANDROID_AVD_HOME'=>@temporary, 'TMPDIR'=>@temporary}
    Open3.capture3(env, '/bin/zsh', '-f', '-c', 'source "$1" || exit $?; ' + body, 'test', @library, stdin_data: input)
  end

  def test_android_submit_name_creates_once_without_more_choices
    body = <<~'ZSH'
      android_prepare_context
      ANDROID_SIM_SDKMANAGER=fixture
      ANDROID_SIM_AVDMANAGER=fake_create
      ANDROID_SIM_ABI=arm64-v8a
      ANDROID_SIM_AVDS=$'Used\npixel_8_API_36_arm64_v8a'
      android_device_rows() { print -r -- $'Pixel 8\tpixel_8'; }
      android_choose() { ANDROID_SIM_SELECTED="$2"; }
      android_select_image() { ANDROID_SIM_IMAGE='system-images;android-36;google_apis;arm64-v8a'; }
      jobs_fzf_pick() { return 99; }
      fake_create() { [[ "$1 $2 $3" == "create avd -n" ]] || return 98; print -r -- "CREATE:$4"; }
      jobs_prompt_tee() { /bin/cat; }
      android_timed() { print -r -- "$ANDROID_SIM_NEW_AVD"; }
      android_launch() { print -r -- "START:$1"; }
      android_create
    ZSH
    %w[📱双击初始化 🚀双击启动].each do |action|
      name = "【MacOS】#{action}Android模拟器.command"
      entry = File.join(ROOT, name, name)
      {"\n"=>"pixel_8_API_36_arm64_v8a_2", "../bad\nused\nTest-8.0\n"=>"Test-8.0", "q\n"=>"q"}.each do |input, expected|
        out, err, status = simulator_fixture(entry, body, input)
        assert status.success?, out + err
        assert_equal ["CREATE:#{expected}", "START:#{expected}"], out.lines.map(&:chomp).grep(/^(CREATE|START):/)
      end
      out, err, status = simulator_fixture(entry, body)
      assert_equal 130, status.exitstatus, out + err
      refute_match(/^(CREATE|START):/, out)
    end
  end

  def test_android_existing_avd_skips_name_and_new_avd_returns_to_image
    package = '【MacOS】🚀双击启动Android模拟器.command'
    entry = File.join(ROOT, package, package)
    body = <<~'ZSH'
      android_prepare_context
      ANDROID_SIM_AVDS=Existing
      android_choose() { ANDROID_SIM_SELECTED="${2%%$'\n'*}"; }
      android_launch() { print -r -- "START:$1"; }
      jobs_simulator_read_name() { print NAME; return 20; }
      android_menu || exit $?
      ANDROID_SIM_SDKMANAGER=fixture
      android_device_rows() { print -r -- $'Pixel 8\tpixel_8'; }
      android_select_image() {
        print IMAGE
        (( ${ANDROID_IMAGE_MENU_SHOWN:-0} )) && return 130
        ANDROID_IMAGE_MENU_SHOWN=1
        ANDROID_SIM_IMAGE='system-images;android-36;google_apis;arm64-v8a'
      }
      android_create
    ZSH
    out, err, status = simulator_fixture(entry, body)
    assert_equal 130, status.exitstatus, out + err
    assert_equal %w[START:Existing IMAGE NAME IMAGE], out.lines.map(&:chomp).grep(/^(START:|NAME|IMAGE)/)
  end

  def test_android_flutter_creation_refreshes_without_picking_a_physical_device
    entry = Dir.glob(File.join(ROOT, '*运行*Android*', '*.command')).first
    functions = File.read(entry)[/^  android_running_serials\(\).*?^  get_or_start_android_emulator\(\).*?^  \}\n/m]
    refute_nil functions
    package = '【MacOS】📱双击初始化Android模拟器.command'
    FileUtils.mkdir_p(File.join(@temporary, package))
    File.write(File.join(@temporary, package, package), "print -r -- CREATE:\"$1\"\n: > \"$HOME/created\"\n")
    body = <<~'ZSH'
      PATH=/usr/bin:/bin
      ANDROID_HOME="$HOME/android"
      SCRIPT_PATH="$HOME/run/entry.command"
      flutter_cmd=(flutter)
      success_echo() { :; }
      note_echo() { :; }
      error_echo() { print -u2 -r -- "$*"; }
      jobs_flutter_sdk_command() {
        print 'Phone • abc123 • android-arm64 • Android'
        if [[ -e "$HOME/created" ]]; then
          print 'Pixel • emulator-5554 • android-arm64 • Android'
        fi
      }
      android_pick_target() {
        print -rl -- "$@"
        if [[ -e "$HOME/created" ]]; then
          [[ "$1" == '运行 emulator-5554' ]] || return 99
          REPLY="$1"
        else
          [[ "$2" == '新建 Android 模拟器' ]] || return 99
          REPLY="$2"
        fi
      }
      get_or_start_android_emulator || exit $?
      print -r -- "DEVICE:$device_id"
    ZSH
    output, status = Open3.capture2e({'HOME'=>@temporary}, '/bin/zsh', '-f', '-c', functions + body)
    assert status.success?, output
    assert_equal 1, output.scan('CREATE:--create').size
    assert_includes output, 'DEVICE:emulator-5554'
    refute_includes output, 'abc123'
  end

  def test_harmony_submit_name_creates_once_without_more_choices
    package = '【MacOS】📱双击初始化鸿蒙模拟器.command'
    entries = [File.join(ROOT, package, package)]
    [OPEN, RUN].each { |folder| entries << File.join(folder, '【MacOS】HarmonySimulator.zsh/【MacOS】HarmonySimulator.zsh') }
    body = <<~'ZSH'
      HS_PREFERRED_ROW=$'Phone\t6.0\t6.0.1'
      HS_ROWS=("$HS_PREFERRED_ROW")
      HS_NAMES=('Used')
      HS_START=1
      jobs_fzf_pick() { return 99; }
      hs_review_licenses() { print LICENSE; }
      hs_query_output() { print '[]'; }
      hs_json() { [[ "$1" == names || "$1" == verify ]]; }
      hs_bind_created_sdk() { return 0; }
      hs_run_command() { print -r -- "$1:$2"; }
      hs_select_image || exit $?
      hs_create_and_verify
    ZSH
    entries.each do |entry|
      {"\n"=>/\AJobsHarmony_Phone_\d{8}_\d{6}\z/, "bad-name\nused\nMy Phone+2\n"=>/\AMy Phone\+2\z/}.each do |input, expected|
        out, err, status = simulator_fixture(entry, body, input)
        assert status.success?, out + err
        selected = out[/^-create:(.+)$/, 1]
        assert_match expected, selected
        assert_equal ["-create:#{selected}", 'LICENSE', "-start:#{selected}"], out.lines.map(&:chomp).grep(/^(-create:|LICENSE|-start:)/)
      end
      out, err, status = simulator_fixture(entry, body)
      assert_equal 130, status.exitstatus, out + err
      refute_match(/^-create:/, out)
      out, err, status = simulator_fixture(entry, "hs_parse --name Named || exit $?\n" + body)
      assert status.success?, out + err
      assert_includes out, '-create:Named'
    end
  end

  def test_harmony_name_back_returns_to_system_before_type
    body = <<~'ZSH'
      HS_ROWS=($'Phone\t6.0\t6.0.1' $'Phone\t5.0\t5.0.1' $'Tablet\t6.0\t6.0.1')
      jobs_fzf_pick() {
        if [[ "$1" == '设备类型' ]]; then
          print TYPE
          JOBS_FZF_SELECTED="$3"
        else
          print VERSION
          JOBS_FZF_SELECTED="$3"
        fi
      }
      first=1
      jobs_simulator_read_name() {
        if (( first )); then first=0; return 20; fi
        REPLY=Phone
      }
      hs_select_image
    ZSH
    out, err, status = simulator_fixture(File.join(RUN, '【MacOS】HarmonySimulator.zsh/【MacOS】HarmonySimulator.zsh'), body)
    assert status.success?, out + err
    assert_equal %w[TYPE VERSION VERSION], out.lines.map(&:chomp).grep(/^(TYPE|VERSION)$/)
  end
  def test_query_timeout_stops_child_before_late_write
    script=File.join(@temporary,'query.sh');marker=File.join(@temporary,'late')
    File.write(script,"#!/bin/sh\n(sleep 3; touch \"$1\") &\nwait\n");File.chmod(0755,script)
    _,_,status=shell('jobs_harmony_query "$1" 1 "$2" "$3"',File.join(@temporary,'query.log'),script,marker)
    assert_equal 124,status.exitstatus
    sleep 3
    refute File.exist?(marker)
  end
  def test_quick_start_failure_is_reported
    fake=File.join(@temporary,'Emulator');File.write(fake,"#!/bin/sh\nexit 7\n");File.chmod(0755,fake)
    output,status=Open3.capture2e('/bin/zsh','-c','source "$1"; HS_BIN="$2"; HS_LOG="$3"; jobs_harmony_start_backend Phone','test',File.join(OPEN,'【MacOS】HarmonySimulator.zsh/【MacOS】HarmonySimulator.zsh'),fake,File.join(@temporary,'log'))
    assert_equal 7,status.exitstatus,output
    assert_includes output,'启动失败'
  end
  def test_new_entry_syntax_and_readonly_help
    Dir.glob(File.join(ROOT,'*')).select{|p|File.directory?(p)&&File.basename(p).match?(/初始化Android|初始化鸿蒙|实例化的鸿蒙|鸿蒙模拟器）/)}.each do |package|
      Dir.glob(File.join(package,'**/*.{command,zsh}')).select { |file| File.file?(file) }.each do |file|
        output,status=Open3.capture2e('/bin/zsh','-n',file);assert status.success?,output
      end
      command=File.join(package,File.basename(package));output,status=Open3.capture2e('/bin/zsh',command,'--help')
      assert status.success?,output
    end
  end
end
