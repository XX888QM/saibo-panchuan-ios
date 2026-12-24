# 开发说明

项目简介、截图和许可见 [README](../README.md)，画面、手感和功能的现状见 [设计文档](设计文档.md)。

## 结构

七件文玩由 `iOS/Stage3D` 实时绘制：`PalmRig`、`StrandRig`、`HandRigs` 只算动作和碰撞，`StageScene` 摆灯光和物件，`StageView` 处理手势与逐帧绘制，`StageStudio` 离屏出案头、今昔和留影用的图。盘的时候目标 60Hz，停手后降频，10 秒没动静就完全停画。iOS 17 或三维加载失败时使用 `GameDrawing` 的平面画法。

## 构建和自检

```bash
xcodegen generate
xcodebuild -project SaiboPanchuan.xcodeproj -scheme SaiboPanchuan -configuration Debug -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

本地自检（不依赖测试框架）：

```bash
swiftc iOS/Sources/PatinaRules.swift tests/CircleCounterTests.swift -o /tmp/saibo-circle-tests && /tmp/saibo-circle-tests
swiftc iOS/Sources/KeepsakeStore.swift iOS/Sources/Journal.swift tests/KeepsakeTests.swift -o /tmp/saibo-keepsake-tests && /tmp/saibo-keepsake-tests
swiftc iOS/Sources/Journal.swift iOS/Sources/Seasons.swift iOS/Sources/KeepsakeStore.swift tests/JournalTests.swift -o /tmp/saibo-journal-tests && /tmp/saibo-journal-tests
swiftc iOS/Sources/WalnutPhysics.swift tests/WalnutPhysicsTests.swift -o /tmp/saibo-physics-tests && /tmp/saibo-physics-tests
swiftc -O -assert-config Debug iOS/Stage3D/PalmRig.swift tests/PalmRigTests.swift -o /tmp/saibo-palm-tests && /tmp/saibo-palm-tests
swiftc -O -assert-config Debug iOS/Stage3D/PalmRig.swift iOS/Stage3D/StrandRig.swift iOS/Stage3D/HandRigs.swift iOS/Stage3D/StageHands.swift tests/HandRigTests.swift -o /tmp/saibo-hand-tests && /tmp/saibo-hand-tests
swiftc iOS/Sources/GameState.swift iOS/Sources/CollectionProfile.swift iOS/Sources/PatinaRules.swift iOS/Sources/Practice.swift iOS/Sources/BeadMotion.swift iOS/Sources/KeepsakeStore.swift iOS/Sources/Journal.swift iOS/Sources/Seasons.swift tests/ProgressTests.swift -o /tmp/saibo-progress-tests && /tmp/saibo-progress-tests
swiftc iOS/Sources/BeadMotion.swift tests/BeadMotionTests.swift -o /tmp/saibo-bead-tests && /tmp/saibo-bead-tests
swiftc Shared/WatchMessage.swift tests/WatchTransferExpiryTests.swift -o /tmp/saibo-watch-expiry-tests && /tmp/saibo-watch-expiry-tests
swiftc Shared/WatchMessage.swift iOS/Sources/CloudBackup.swift iOS/Sources/WatchReceipts.swift iOS/Sources/KeepsakeStore.swift iOS/Sources/Journal.swift tests/BackupSyncTests.swift -o /tmp/saibo-backup-sync-tests && /tmp/saibo-backup-sync-tests
```

若当前选择 CommandLineTools，在命令前加 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` 并通过 `xcrun swiftc` 编译。

纪念照恢复回归使用独立的 iOS 模拟器测试 App。先启动模拟器，再把下面的占位符换成它的 UDID。

```bash
bash tests/run-photo-restore-sim.sh <模拟器UDID>
```

回归覆盖连续恢复两份进度、中断后继续、现有本机纪念照及原完整回退文件的保留。Watch 回归覆盖七天边界、迟到回调和新旧去重记录。手表与手机通过真实会话补发仍需配对真机验证。

明暗主题与分享渲染自检（先启动 iOS 模拟器，将 `<模拟器UDID>` 替换为其标识）：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swiftc -parse-as-library -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios17.0-simulator $(rg --files iOS/Sources iOS/Stage3D Shared -g '*.swift' -g '!SaiboPanchuanApp.swift') tests/AppearanceTests.swift -o /tmp/saibo-appearance-tests
xcrun simctl spawn <模拟器UDID> /tmp/saibo-appearance-tests
```
