# `【MacOS】📦双击打包Flutter.Android.command`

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
  - [Flutter SDK获取前置](#jobs-toc-heading-7)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

交互构建 [**Flutter**](https://flutter.dev/) 的 [**Android**](https://developer.android.com) 产物。入口：[同名脚本](<./【MacOS】📦双击打包Flutter.Android.command>)。

## <span id="jobs-toc-heading-2" data-jobs-toc="v2">一、功能覆盖 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

- 识别工程和 [**FVM**](https://fvm.app)。
- 选择 APK/AAB、flavor、debug/release/profile。
- 检查或选择 JDK，处理 jenv/[**Android**](https://developer.android.com) SDK。
- 执行构建并在失败时输出诊断。

## <span id="jobs-toc-heading-3" data-jobs-toc="v2">二、输入、选项与产物 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

| 项目 | 当前行为 |
| --- | --- |
| 输入与默认值 | 拖入含 pubspec.yaml 与 lib/ 的工程；依次选择 APK / AAB、构建模式、JDK，flavor 可留空；上次有效 JDK 排首项 |
| 输出与作用位置 | 工程 build/app/ 下 APK 或 AAB、Java 版本配置与日志 |
| 依赖 | [**Flutter**](https://flutter.dev/)/[**FVM**](https://fvm.app)、[**Android**](https://developer.android.com) SDK、JDK、jenv、[**Homebrew**](https://brew.sh/)、[**fzf**](https://formulae.brew.sh/formula/fzf) 与网络 |

## <span id="jobs-toc-heading-4" data-jobs-toc="v2">三、运行方式 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

在本 README 所在目录打开终端，也可双击同名 `.command`。先阅读内置自述，确认显示的目标再继续；`Ctrl+C` 可取消。

选择面板用 `Enter` 确认当前高亮项；JDK、构建模式和 flavor 输入页按 `←` 依次返回构建模式、flavor 和 APK / AAB 类型。返回时保留已填写的 flavor，再次输入时回车沿用。`Esc` / `Ctrl+C`、空选或选择器失败立即停止，不默认选择 APK，也不安装 JDK、写入 Java 配置或开始构建。依赖自检仍在构建计划选择之前进行。

```shell
zsh './【MacOS】📦双击打包Flutter.Android.command'
```

## <span id="jobs-toc-heading-5" data-jobs-toc="v2">四、风险与能力边界 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

可能安装/切换 JDK、写 Java 配置、clean/pub get；签名必须由工程预先正确配置。不会代替密钥管理或商店上传。

## <span id="jobs-toc-heading-6" data-jobs-toc="v2">五、日志与核对 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

运行状态输出到终端；日志由脚本的 `LOG_FILE` 指定，通常位于系统临时目录、以脚本名去扩展名后加 `.log` 命名。部分业务阶段会重新设置日志，请以实际回显为准。

完成后核对：工程 build/app/ 下 APK 或 AAB、Java 版本配置与日志。核对实际目标、终端输出和退出状态；发现错误时保留日志，先确认停止阶段与现存产物再重试。

**终端配色保护：** 独立运行时，在支持完整保存与恢复配色的交互终端中临时使用黑底白字及统一强调色；正常结束、失败或可捕获中断后恢复进入前的配色，不修改终端全局偏好或 Shell 启动配置。不支持完整保护、无交互终端、`NO_COLOR`、既有纯文本模式和 Sourcetree 场景不切换配色，并沿用纯文本输出约定。强制终止（如 `kill -9`）无法由脚本自身保证恢复，请使用运行时显示的独立恢复入口。

Homebrew 下载按当前公网出口选源。仅中国大陆出口优先测试清华和中科大镜像。境外和地区未知时只测官方线路，低速或失败重试也不访问大陆镜像。跳过更新且无需下载时不探测。保留用户显式源，不改全局配置。 交互终端的退出码零绿、非零红，日志为纯文本。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>


### <span id="jobs-toc-heading-7" data-jobs-toc="v2">Flutter SDK获取前置</span><!-- jobs-toc:heading-end -->

所有实际Flutter调用通过随包SDK适配器：首次Dart/engine补齐先检测来源和网络，失败持续退避重试至成功或用户中断；首个FVM调用也先校验其已确认的外部Dart运行时。明确的平台在build/run前单独预缓存，真实设备平台来自设备JSON；不改全局源、代理、Shell或Git配置。SDK获取重试只作用于前置阶段；原工程业务参数、诊断与恢复流程保持原设计，不由选路额外重放。请随入口保留完整Scripts目录。

原有诊断阶段的构建校验与正式构建次数保留；二者均在已准备Android平台SDK后执行。
