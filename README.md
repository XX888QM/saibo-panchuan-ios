# 赛博盘串 · Saibo Panchuan

[中文](#中文) | [English](#english)

![核桃、手串、案头和今昔对照 / Walnuts, beads, the desk and the then-and-now view](docs/images/overview.jpg)

## 中文

赛博盘串是一款 iPhone 上的电子文玩解压应用：盘核桃、捻手串、揉葫芦、敲木鱼。东西在手底下转，光留在原处，纹路从光底下滑过去；盘久了，颜色慢慢变深变亮。全部用 Swift 编写，没有第三方运行库，没有账号、广告和付费。

源代码公开，**禁止商用**。

App Store：[赛博盘串](https://apps.apple.com/cn/app/id6801226042)

### 内容

- **七件文玩**：狮子头核桃、小叶紫檀、橄榄核、星月菩提、金刚菩提、葫芦、木鱼，用 RealityKit 实时绘制，手感、声音和震动各不相同。
- **养色**：高处先亮先深，沟里慢慢跟上；放着不盘也不会退。
- **今昔对照**：同一个角度、同一束光，拖着看它变了多少。
- **静一静**：三分钟静心，雨夜、溪声、松风、古寺四种睡前声景，木鱼可以自动敲。
- **带在身边**：小组件、灵动岛和实时活动、Apple Watch 敲木鱼和数珠，进度可备份到自己的 iCloud。

### 运行

需要 macOS、Xcode 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。立体画面要 iOS 18.0 或更高，iOS 17 上是平面画面；手表端要 watchOS 10.0 或更高。

```sh
xcodegen generate
open SaiboPanchuan.xcodeproj
```

选一个 iPhone 模拟器直接运行。装到自己的手机上时，请把 `project.yml` 里的开发团队和 Bundle ID，以及 `iOS/Config`、`Widgets`、`Shared/SharedSnapshot.swift` 里的 App Group 换成你自己的，再执行一次 `xcodegen generate`。

### 目录

| 位置 | 内容 |
| --- | --- |
| `iOS/Sources` | 界面、存档、声音和业务规则 |
| `iOS/Stage3D` | 三维画面、动作碰撞、包浆材质和对应的模型、贴图、声音 |
| `Widgets`、`Watch`、`Shared` | 小组件和实时活动、手表端、三端共用的数据约定 |
| `iOS/WalnutLab`、`iOS/Walnut3D` | 核桃手感的试手工程，不随正式版发布 |
| `tests` | 不依赖测试框架的自检 |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | 结构、构建和自检命令 |
| [docs/设计文档.md](docs/设计文档.md) | 画面、手感和功能的详细说明 |

### 许可

Required Notice: Copyright (c) 2026 XX888QM (https://github.com/XX888QM/saibo-panchuan-ios)

代码和本项目制作的素材按 [PolyForm Noncommercial License 1.0.0](LICENSE) 授权：可以在非商业用途下使用、修改和分享，分享时要带上许可证和上面这行声明。**不能**用来卖钱、放广告、接内购，也不能换个名字上架赚钱。

- 第三方录音按各自的许可使用，清单见 [CREDITS.md](CREDITS.md)。
- “赛博盘串”的名称和应用图标不在授权范围内。发布自己的版本请换名字、图标和 Bundle ID。

## English

Saibo Panchuan is an iPhone app for unwinding with the things Chinese collectors keep in their hands: walnuts, bead strands, a gourd and a wooden fish. The light stays where it is while the piece turns under your fingers, and the color slowly deepens the more you handle it. It is written entirely in Swift, with no third-party runtime libraries, accounts, ads or purchases. The interface is in Simplified Chinese.

The source code is public. **Commercial use is not allowed.**

App Store: [赛博盘串](https://apps.apple.com/cn/app/id6801226042)

### What is in the app

- **Seven pieces**: lion-head walnuts, red sandalwood, olive pits, moon-and-star bodhi, rudraksha, a gourd and a wooden fish, drawn in real time with RealityKit. Each has its own feel, sound and haptics.
- **Patina**: raised areas darken and shine first and the grooves follow. Nothing fades when you stop.
- **Then and now**: drag to compare the same piece at the same angle in the same light.
- **Quiet time**: a three-minute stillness timer, four bedtime soundscapes, and a wooden fish that can keep its own beat.
- **Around the system**: widgets, Live Activities, an Apple Watch app, and backup to your own iCloud.

### Build and run

You need macOS, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The 3D view requires iOS 18.0 or later, and iOS 17 falls back to flat drawing. The watch app requires watchOS 10.0 or later.

```sh
xcodegen generate
open SaiboPanchuan.xcodeproj
```

Choose an iPhone simulator and run. To install it on your own device, set your own team and bundle IDs in `project.yml`, change the App Group in `iOS/Config`, `Widgets` and `Shared/SharedSnapshot.swift`, then run `xcodegen generate` again.

More detail, in Chinese: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) and [docs/设计文档.md](docs/设计文档.md).

### License

Required Notice: Copyright (c) 2026 XX888QM (https://github.com/XX888QM/saibo-panchuan-ios)

The code and the assets made for this project are licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE). You may use, change and share them for noncommercial purposes, and copies must include the license and the notice above. You may **not** sell the app, run ads or in-app purchases in it, or publish a renamed version for profit.

- Third-party recordings keep their own licenses, listed in [CREDITS.md](CREDITS.md).
- The name "赛博盘串" and the app icon are not covered by the license. If you publish your own version, use your own name, icon and bundle ID.
