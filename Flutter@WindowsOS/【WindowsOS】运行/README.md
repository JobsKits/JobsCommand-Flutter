# `运行`

![Jobs出品，必属精品](https://picsum.photos/1500/400)

<!-- jobs-toc:start -->
<!-- jobs-toc:source {"v":2,"token":"[toc]"} -->
<details>
<summary>📚 目录（点击展开 / 收起）</summary>

- [🔥 前言](#%E5%89%8D%E8%A8%80)
- [一、功能入口](#jobs-toc-heading-2)
- [二、运行与作用范围](#jobs-toc-heading-3)

</details>
<!-- jobs-toc:end -->

---

## 🔥 <span id="前言">前言</span>

本目录按当前能力划分入口。先从下面选择具体功能，再阅读相邻说明核对输入、默认选项、产物和风险。

## <span id="jobs-toc-heading-2" data-jobs-toc="v2">一、功能入口 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

| 功能说明 | 当前覆盖 |
| --- | --- |
| [【WindowsOS】☀️双击运行Flutter项目（Android 模拟器） .ps1](<./【WindowsOS】☀️双击运行Flutter项目（Android 模拟器） .ps1/README.md>) | 启动所选 AVD 后选择 [**Android**](https://developer.android.com) 设备运行 [**Flutter**](https://flutter.dev/) 工程 |
| [【WindowsOS】🎈双击真机运行项目.ps1](<./【WindowsOS】🎈双击真机运行项目.ps1/README.md>) | 只从已连接和授权的 Android 真机中选择设备运行工程 |
| [【WindowsOS】🚀双击启动Android模拟器.ps1](<./【WindowsOS】🚀双击启动Android模拟器.ps1/README.md>) | 从可刷新的 AVD 列表启动已有模拟器，末项可新建；也可用 -Mode Create 直接准备工具链并新建设备 |
| [【WindowsOS】📱双击初始化Android模拟器.ps1](<./【WindowsOS】📱双击初始化Android模拟器.ps1/README.md>) | 选择设备型号和本机架构匹配的系统映像，创建唯一 AVD 并启动。缺失 SDK / JDK / 命令行工具可按首屏授权补齐，SDK 许可由本人阅读确认；已有设备与健康组件保留。 |
| [【WindowsOS】📱双击初始化鸿蒙模拟器.ps1](<./【WindowsOS】📱双击初始化鸿蒙模拟器.ps1/README.md>) | 准备官方 DevEco Emulator 与 Release 系统镜像，选择镜像后创建唯一鸿蒙实例，校验名称、设备类型与版本，再启动。缺工具采用固定 SDL 镜像快照并校验摘要，系统镜像由官方工具下载；许可须本人阅读确认。 |
| [【WindowsOS】📱双击打开已实例化的鸿蒙模拟器.ps1](<./【WindowsOS】📱双击打开已实例化的鸿蒙模拟器.ps1/README.md>) | 仅列出并启动已有鸿蒙实例，不下载工具或镜像、不创建设备。空列表可原地刷新，取消不启动。 |
| [【WindowsOS】☀️双击运行Flutter项目（鸿蒙模拟器）.ps1](<./【WindowsOS】☀️双击运行Flutter项目（鸿蒙模拟器）.ps1/README.md>) | 从可刷新的列表选择已有鸿蒙实例或新建，再等待 Flutter 发现受支持的鸿蒙模拟器，选择设备、执行 pub get 和 run。显式 SDK 优先，其次项目 FVM 与 PATH；缺失 FVM 绑定或没有 HAP 能力即停止，不自动换成普通 Flutter。 |

## <span id="jobs-toc-heading-3" data-jobs-toc="v2">二、运行与作用范围 <a href="#前言" style="font-size:17px; color:green;"><b>🔼</b></a> <a href="#🔚" style="font-size:17px; color:green;"><b>🔽</b></a></span><!-- jobs-toc:heading-end -->

在选中的脚本包目录双击入口，或按它自己的命令示例运行；不要一次执行本目录所有脚本。目录清单仅为导航，不会自动安装、修复、清理或发布。

**新建 Android / 鸿蒙模拟器** 选定机型和系统后可输入模拟器名称，直接回车采用提示中的默认名。提交有效名称即创建并启动，重名或格式不符只重问名称。按 Ctrl+C 或输入结束会取消新建。已有实例直接启动，首次授权和官方许可保留。

Android 名称以英文字母或数字开头，可含下划线、点和连字符，最长 80 位，末尾不能是点。鸿蒙名称以英文字母开头，可含英文字母、数字、下划线、加号和空格，最长 64 位，末尾不能是空格。两者均排除 Windows 保留名。

真机、已有模拟器以及 Flutter 已发现设备的详情都提供「刷新设备」。有创建权限的模拟器实例清单最后提供「新建模拟器…」。分类链接按主实现确定日志、确认方式与产物。运行前核对真实目标，已有输出和工程改动按对应说明保护。

[返回仓库说明](./../../README.md)。

<a id="🔚" href="#前言" style="font-size:17px; color:green; font-weight:bold;">我是有底线的➤点我回到首页</a>
