# Mystic iPhone 版（遥控器）

在 iPhone 上打字，让家里电脑上的 Mystic 去执行；能看到执行步骤和结果，危险操作会先弹确认。

## 怎么用
1. 电脑上开着 Mystic，在「手机连接」里找到地址（比如 `192.168.1.5:8765`）。
2. 手机和电脑连同一个 WiFi（在外面就两边都装 Tailscale，用 100. 开头的地址）。
3. 打开 App，填地址，点连接。第一次会问「允许查找本地网络设备」，点允许。

## 下载
最新安装包直链（每次打包自动更新）：
https://github.com/langhua98/Mystic/releases/download/latest/Mystic-unsigned.ipa

## 打包
推到 `main` 分支，或在 GitHub 的 Actions 页面手动点「Run workflow」，
云端 macOS 会自动编译，在这次运行的页面底部下载 `Mystic-unsigned-ipa`（解压后是 `Mystic-unsigned.ipa`）。

这个安装包**没有签名**，要用 AltStore / SideStore / 爱思助手 用你自己的 Apple ID 签名后安装。
免费 Apple ID 签的 7 天后失效，到时重新签一次即可。以后有了苹果开发者账号可以改成自动上传 TestFlight。

## 代码结构
- `project.yml`：XcodeGen 工程描述（云端自动生成 Xcode 工程）
- `Mystic/API.swift`：调用电脑端接口（/api/chats、/api/chat、/api/send、/api/choose、/api/stop）
- `Mystic/AppModel.swift`：连接、对话列表、单个对话的轮询
- `Mystic/ChatView.swift`：聊天界面、执行步骤卡片、确认卡片
