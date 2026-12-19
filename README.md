# PocketPaw

这是一个**为自家毛孩子做的纯原生 macOS 桌面宠物 App**（Swift + AppKit，零第三方依赖），把一张小狗照片变成能趴在屏幕角落陪你上班、互动、提醒喝水下班的桌面小搭子。

## 主要功能

- **无边框透明悬浮与点击穿透**：只对宠物轮廓和悬浮操作条响应鼠标，点空白处照常回消息、改文档；常驻顶部菜单栏小爪子图标，不占程序坞。
- **轻互动与装扮**：悬停浮出快捷胶囊（喂冻干、扔网球、陪打工、哄睡、装扮），揉头会眯眼吐舌飘爱心，捏尖叫鸡触发歪头杀；支持暖金圆框眼镜、酷黑墨镜、派对帽、红领巾搭配。
- **底部散步与 4 档体型**：提供「迷你 / 小巧 / 标准 / 大只」四档尺寸；打开「桌面底边散步」开关后，默认小边牧会基于 6 层拆分骨骼部件贴着程序坞顶沿平滑迈步溜达。
- **陪打工模式（拍键盘）**：全局监听按键节奏（**不读取任何输入文字内容**），每敲一个字小爪子就同步拍打桌面小键盘并计数。
- **实用轻提醒**：内置专注倒计时、喝水与起身提醒、下班倒计时、低电量与充电提醒，以及一键关灯哄睡。
- **导入自家毛孩子照片**：支持从本地选择照片，通过 macOS 原生 Vision 自动抠图替换默认小边牧「糯米」。

## 系统要求与说明

- **目前仅支持 macOS 14.0+（Apple Silicon `arm64`）**，暂未提供 Windows / Linux 版本。
- 若需在微信、文档等其他应用内联动「陪打工」拍键盘效果，请在系统设置中授予 **辅助功能（Accessibility）** 权限；不授权仍可正常互动、散步、提醒与哄睡。
- 默认使用内置的一套边牧幼犬「糯米」姿态素材，也支持随时在菜单栏里换成你自家毛孩子的照片或一键恢复默认。

## 构建、运行与测试

在仓库根目录执行：

```bash
# 运行行为、步态、音效与唤醒恢复回归测试
bash macos-app/Tests/behavior.sh

# 编译、打包并本地签名生成 dist/PocketPaw.app
bash macos-app/build.sh

# 完整构建与包体校验（签名、架构、系统版本、资源一致性与 QA 渲染）
bash macos-app/Tests/verify.sh

# 启动应用
open dist/PocketPaw.app
```

仅修改 Swift 代码且已有 `dist/PocketPaw.app` 时，可复用包内资源快速重编：

```bash
POCKETPAW_USE_BUNDLED_RESOURCES=1 bash macos-app/build.sh
```

## 目录结构

```text
PocketPaw/
├── assets/
│   ├── cutout/          # 默认小边牧透明抠图与走路 6 层部件
│   └── raw/             # 原始姿态图片（用于应用图标生成等）
├── macos-app/
│   ├── Sources/         # Swift / AppKit 全部源代码
│   ├── Tests/           # 行为测试与包体校验脚本
│   ├── build.sh         # 编译、生成图标、打包与本地签名脚本
│   └── DESIGN.md        # 架构与交互设计说明
├── scripts/
│   ├── rig_walk.swift   # 将 walk3.png 拆分为 6 层走路骨骼部件
│   └── matting.swift    # 原生 Vision 自动抠图工具源码
├── README.md
├── LICENSE
└── .gitignore
```

## 许可协议

本项目采用 [MIT License](LICENSE) 开源。
