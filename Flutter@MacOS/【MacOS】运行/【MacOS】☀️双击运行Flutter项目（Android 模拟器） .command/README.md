# `【MacOS】☀️双击运行Flutter项目（Android 模拟器） .command`

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、功能覆盖](#jobs-toc-heading-2)
- [二、输入、选项与产物](#jobs-toc-heading-3)
- [三、运行方式](#jobs-toc-heading-4)
- [四、风险与能力边界](#jobs-toc-heading-5)
- [五、日志与核对](#jobs-toc-heading-6)
- [六、运行规则补充（脚本统一）](#jobs-toc-heading-7)
  - [SDK网络与获取](#jobs-toc-heading-8)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

准备 [**Android**](https://developer.android.com) 工具链、模拟器并运行 [**Flutter**](https://flutter.dev/) 项目。入口：[同名脚本](<./【MacOS】☀️双击运行Flutter项目（Android 模拟器） .command>)。

## <span id="jobs-toc-heading-2" data-jobs-toc="v2">一、功能覆盖 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

- 检查 [**Homebrew**](https://brew.sh/)、jenv、JDK、[**Android**](https://developer.android.com) SDK 与 build-tools。
- 选择已连接的模拟器，或启动指定 AVD。新建时调用同级[初始化 Android 模拟器](<../【MacOS】📱双击初始化Android模拟器.command/README.md>)。选好机型和系统映像后，可输入名称并回车，也可直接回车采用默认名（如 `pixel_8_API_36_arm64_v8a`）。提交后直接创建并启动，无须再次确认。默认名冲突时自动加序号，自定义名称重复或无效则重新输入。名称限 1–80 个英文字母、数字、下划线、点或连字符，首位为字母或数字。创建后回到设备列表，待开机后刷新并选择运行目标。已有设备不询问名称。
- 识别 [**FVM**](https://fvm.app)。
- 处理依赖和 clean。
- 按 flavor、模式和 [**Dart**](https://dart.dev) 入口运行。
- 输出诊断。

## <span id="jobs-toc-heading-3" data-jobs-toc="v2">二、输入、选项与产物 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

| 项目 | 当前行为 |
| --- | --- |
| 输入与默认值 | 拖入工程或 Dart 入口；通过菜单选择模拟器、构建模式和可选动作 |
| 输出与作用位置 | Android AVD、SDK 缓存、工程依赖/构建产物、桌面快捷入口 |
| 依赖 | [**Flutter**](https://flutter.dev/) 或 [**FVM**](https://fvm.app)、[**Android**](https://developer.android.com) SDK、adb、JDK、[**fzf**](https://formulae.brew.sh/formula/fzf)、[**Homebrew**](https://brew.sh/)、网络 |

## <span id="jobs-toc-heading-4" data-jobs-toc="v2">三、运行方式 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

在本 README 所在目录打开终端，也可双击同名 `.command`。先阅读内置自述，确认显示的目标再继续；`Ctrl+C` 可取消。

```shell
zsh './【MacOS】☀️双击运行Flutter项目（Android 模拟器） .command'
```

## <span id="jobs-toc-heading-5" data-jobs-toc="v2">四、风险与能力边界 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

会安装工具、配置 Java、清理和更新工程依赖；不是纯启动器。实际选中设备、命令及 Java 版本必须以终端回显核对。

## <span id="jobs-toc-heading-6" data-jobs-toc="v2">五、日志与核对 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

运行状态输出到终端；日志由脚本的 `LOG_FILE` 指定，通常位于系统临时目录、以脚本名去扩展名后加 `.log` 命名。部分业务阶段会重新设置日志，请以实际回显为准。

完成后核对：Android AVD、SDK 缓存、工程依赖/构建产物、桌面快捷入口。核对实际目标、终端输出和退出状态；发现错误时保留日志，先确认停止阶段与现存产物再重试。

**终端配色保护：** 独立运行时，在支持完整保存与恢复配色的交互终端中临时使用黑底白字及统一强调色；正常结束、失败或可捕获中断后恢复进入前的配色，不修改终端全局偏好或 Shell 启动配置。不支持完整保护、无交互终端、`NO_COLOR`、既有纯文本模式和 Sourcetree 场景不切换配色，并沿用纯文本输出约定。强制终止（如 `kill -9`）无法由脚本自身保证恢复，请使用运行时显示的独立恢复入口。

## <span id="jobs-toc-heading-7" data-jobs-toc="v2">六、运行规则补充（脚本统一） <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

本轮按所选职责准备必要依赖；健康工具直接复用，缺失/损坏才条件获取并刷新当前进程路径后复检。临时网络失败持续重试，Ctrl+C/EOF 或确定的本地、版本、许可错误停止；只读、未选及卸载不因检查触发安装。原生GUI安装、系统权限、目标SDK构建与设备流程尚待对应系统实机验证。

Homebrew 下载按当前公网出口选源。仅中国大陆出口优先测试清华和中科大镜像。境外和地区未知时只测官方线路，低速或失败重试也不访问大陆镜像。跳过更新且无需下载时不探测。保留用户显式源，不改全局配置。 交互终端的退出码零绿、非零红，日志为纯文本。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>

### <span id="jobs-toc-heading-8" data-jobs-toc="v2">SDK网络与获取</span><!-- jobs-toc:heading-end -->

SDK获取前按实际目标/供应商进行网络检测，SDK失败持续重试，Ctrl+C/终止信号取消；FVM保留原仓库并分离Git与SDK自举，官方归档按真实版本/架构校验SHA256，Brew保留原始下载URL和摘要。SDK环境先准备，构建与run只执行一次，失败保留原码。模块仅修改当前任务子进程环境；移动此包需保留完整Scripts目录。
