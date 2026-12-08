# Mystic iPhone 版（遥控器）

在 iPhone 上打字，让家里电脑上的 Mystic 去执行；能看到执行步骤和结果，危险操作会先弹确认。

## 怎么用
1. 电脑上开着 Mystic，在「手机连接」里找到地址（比如 `192.168.1.5:8765`）。
2. 手机和电脑连同一个 WiFi。
3. 打开 App，填地址，点连接。第一次会问「允许查找本地网络设备」，点允许。

## 在户外用（云端中转）
手机 ⇄ 云端中转（`relay/`）⇄ 家里电脑上的 `mystic_bridge.py` ⇄ 本机 Mystic（127.0.0.1:8765）。
电脑只往外连，路由器不用设置，手机也不用装别的东西。

1. **部署中转（只做一次）**：把 `relay/` 目录传到一个 Docker 类型的 Hugging Face Space（或任意带 https 的服务器），
   得到地址，比如 `https://用户名-mystic-relay.hf.space`。
2. **电脑上开户外连接**（Mystic 开着的时候）：
   ```
   python desktop/mystic_bridge.py --relay https://用户名-mystic-relay.hf.space
   ```
   只用 Python 自带的库。会打印一行「户外连接码」`https://…#…`。中转地址会被记住，下次直接 `python desktop/mystic_bridge.py`。
3. **手机**：把户外连接码完整填进 App 的「户外连接码」。电脑地址和连接码都填的话，在家自动走 WiFi，出门自动切到中转。

安全：连接码里 `#` 后面是电脑的密钥，拿到它就能遥控电脑，别发给别人。怀疑泄露就运行
`python desktop/mystic_bridge.py --new-key` 换一个，旧的立刻作废。中转只存密钥的哈希，不存对话内容。
（Tailscale 方式仍然可用：两边都装 Tailscale，电脑地址填 100. 开头的那个。）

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
- `relay/`：云端中转（aiohttp，可直接作为 Hugging Face Docker Space 部署）
- `desktop/mystic_bridge.py`：在家里电脑上运行，连接中转并转发给本机 Mystic
- `Mystic/API.swift`：调用电脑端接口（/api/chats、/api/chat、/api/send、/api/choose、/api/stop）
- `Mystic/AppModel.swift`：连接、对话列表、单个对话的轮询
- `Mystic/ChatView.swift`：聊天界面、执行步骤卡片、确认卡片
