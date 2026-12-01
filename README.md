# 证件抠图 · iOS App

一个**只做一件事**的 iPhone 应用：拍/选一张身份证照片，自动把证件从背景中抠出来，导出**透明背景 PNG**。

**全部在手机本地运行，照片不联网、不上传、不经过任何第三方服务器。**

---

## 功能

| 功能 | 说明 |
|---|---|
| 自动抠图 | 基于 Apple Vision 文档分割，针对身份证/卡片类平面证件优化 |
| 自动拉正（可选） | 检测证件四角并做透视校正，把拍歪的证件拉正，按身份证比例裁切 |
| 透明背景 | 抠图结果是真正的带 Alpha 通道 PNG，不是白底 |
| 自动裁剪 | 去掉证件周围多余的透明空白 |
| 相册 / 拍照 | 两种输入方式 |
| 本地处理 | 无网络请求、无账号、无埋点 |

技术栈：SwiftUI + Apple Vision + Core Image，最低支持 **iOS 16.0**。

---

## 整体流程

你没有 Mac 也没关系，全程不需要：

```
本项目文件夹  →  上传到 GitHub  →  Actions 自动编译出 IPA  →  下载 IPA
                                                              ↓
                                    Windows 上用 Sideloadly 签名并安装到 iPhone
```

---

## GitHub 打不开怎么办（国内常见问题）

GitHub 在国内经常间歇性打不开，但**整个流程只需要成功打开它两次**：上传代码时、下载 IPA 时。中间编译在云端跑，不需要你在线。按下面顺序试，一般前两步就能解决。

### 方法 1：换手机热点（最快，优先试）

关掉当前 Wi-Fi，开手机热点让电脑连上，再打开 <https://github.com>。
运营商移动网络出口和宽带不同，很多时候一换就通。如果手机流量不多，只用来打开页面、上传几个小文件，流量消耗很小。

### 方法 2：用免费加速工具（Watt Toolkit）

1. 打开国内下载页 <https://gitee.com/rmbgame/SteamTools/releases>（Gitee 国内可直接打开），找到最新版 `Watt Toolkit`，下载 Windows 安装包（`.exe`）。
   - 也可以在微软商店搜「Watt Toolkit」安装。
   - 官网 <https://steampp.net> 目前有时显示维护中，直接用 Gitee 下载页更稳。
2. 安装后打开软件，在「网络加速」里勾选 **GitHub**，点「一键加速」，软件保持后台运行。
3. 再试 <https://github.com>。

这是开源免费工具（原 Steam++），专门解决 GitHub 在国内的访问问题，不需要付费。加速无效时重启软件重新点一次加速；杀毒软件拦截就把它加入白名单。

### 方法 3：修改 hosts（上面都不行再用）

1. 打开「开始菜单」输入 `notepad`，右键「以管理员身份运行」记事本。
2. 在记事本里打开 `C:\Windows\System32\drivers\etc\hosts`（文件类型选「所有文件」才能看到）。
3. 在文件末尾另起一行加入（IP 会变化，失效时去 <https://ipaddress.com/website/github.com> 查最新的）：

```
# GitHub 加速
20.247.166.64 github.com
185.199.108.153 assets-cdn.github.com
185.199.109.153 assets-cdn.github.com
185.199.110.153 assets-cdn.github.com
185.199.111.153 assets-cdn.github.com
```

4. 保存后，按 `Win + R` 输入 `cmd` 回车，在黑窗口里执行：

```
ipconfig /flushdns
```

5. 重开浏览器再试。注意 IPs 会过期，哪天又打不开就重新查一次替换。

### 方法 4：改用国内镜像站的「导入仓库」功能（兜底）

如果实在打不开 GitHub，可以用 CSDN 的 <https://gitcode.com>：注册后找「从 GitHub 导入仓库」。**注意**：镜像站只解决浏览和代码托管，GitHub Actions 通常无法在镜像站运行，所以这只是临时看代码用的，最终构建还是需要 GitHub 能通一次。

---

## 第一步：把项目上传到 GitHub

1. 打开 <https://github.com> 并登录（没有账号就先注册，免费）。
2. 点右上角 `+` → **New repository**。
3. Repository name 填 `IDCardCutout`，选择 **Public**，**不要**勾选 “Add a README file” 等任何初始化选项。
4. 点 **Create repository**。
5. 在仓库页面点 **uploading an existing file**（或 “Add file” → “Upload files”）。
6. 打开本文件夹 `IDCardCutout`，把**里面的内容**（`IDCardCutout.xcodeproj`、`IDCardCutout`、`IDCardCutoutApp.swift` 所在文件夹、`.github` 文件夹等）全部选中拖进去。

   > 注意：要上传 `IDCardCutout` 文件夹**里面的东西**，而不是把整个 `IDCardCutout` 文件夹作为一个文件夹上传。GitHub 网页拖拽会自动展开，确认仓库根目录能看到 `IDCardCutout.xcodeproj` 即可。
   >
   > `.github` 是隐藏文件夹，Windows 资源管理器里看不到，但在拖拽整个内容时会一起上传。

7. 页面底部点 **Commit changes**。

---

## 第二步：云端编译出 IPA

1. 在仓库页面点顶部 **Actions** 标签。
2. 左侧 Workflows 里点 **Build IPA**。
3. 右侧点 **Run workflow** → 分支选 `main`（或 `master`）→ 再点绿色 **Run workflow**。
4. 等待约 5～10 分钟，刷新页面，出现绿色对勾表示构建成功。
   - 如果显示红色叉号，点进去看日志，把报错内容发给我即可。
5. 点进这次运行，页面拉到最下面 **Artifacts** 区域，点击 **IDCardCutout-IPA** 下载一个 zip。
6. 解压 zip，得到 `IDCardCutout.ipa`。

> 每次改代码后重新触发一次构建即可。GitHub 免费额度每月 2000 分钟，个人使用完全够。

---

## 第三步：把 IPA 装到 iPhone（Windows 侧载）

推荐使用 **Sideloadly**，免费、支持 Windows，用你自己的 Apple ID 签名。

1. 电脑访问 <https://sideloadly.io/> 下载 Windows 版并安装。
2. iPhone 用数据线连接电脑，手机上弹出“信任此电脑”时点**信任**，并输入锁屏密码。
3. 打开 Sideloadly：
   - 把 `IDCardCutout.ipa` 拖到软件窗口里；
   - 在 Apple ID 一栏填你的 Apple ID 和密码；
   - 点 **Start** 开始安装。
4. 等待完成，手机桌面会出现「证件抠图」。
5. **首次打开前必须信任开发者**：
   设置 → 通用 → VPN 与设备管理 → 你的 Apple ID → 信任。

### 关于Apple ID 密码

- 如果 Apple ID 开启了双重认证（大部分账号都是），需要在 <https://appleid.apple.com> 登录，在「安全」→「App 专用密码」生成一个，Sideloadly 里填**专用密码**而不是登录密码。
- 建议专门注册一个不重要的 Apple ID 用来侧载，不要用主账号。

### 7 天过期怎么办（重要）

用免费 Apple ID 签名的 App **7 天后证书过期，会打不开**。解决办法：

- 用数据线连上电脑，重新打开 Sideloadly，把 IPA 再拖进去点一次 Start 即可；
- **bundle id 不变，App 和数据都会保留，不会丢**；
- 每 7 天重签一次，或者买 Apple Developer 账号（$99/年）换取 1 年有效期的签名。

> 也可以改用 AltStore（同样有 Windows 版），它能在 Wi-Fi 下自动后台续签，体验更好，但初始设置稍复杂。

---

## 使用方法

1. 打开 App，点「相册」选一张身份证照片，或点「拍照」直接拍。
2. 如果照片拍歪了，打开「自动拉正」开关。
3. 点「开始抠图」，等待 1～3 秒。
4. 预览区是棋盘格背景，显示的就是透明区域。
5. 点「保存到相册」得到透明 PNG，或点「分享」直接发给微信/钉钉等。

### 拍摄建议

- 证件完整入镜，四角不要被裁掉；
- 背景和证件颜色差异越大，识别越准（深色桌面/纯色背景最好）；
- 避免强反光、阴影、手指遮挡边缘；
- 光线均匀时抠图边缘更干净。

---

## 隐私说明

- App 内**没有任何网络请求代码**，不需要联网也能用；
- 没有账号系统、没有统计 SDK、没有崩溃上报；
- 照片只在内存中处理，App 不保存原图，只在你主动点“保存”时把结果写入相册；
- 相机和相册写入权限都只在对应操作时才会请求。

---

## 常见问题

**Q：提示“没有识别到证件”？**
A：证件太小、太模糊、背景和证件颜色太接近都会导致分割失败。换个角度重拍，尽量让证件填满画面。

**Q：抠出来边缘有锯齿/残留背景？**
A：当前是按 Vision 检测到的证件四角生成多边形遮罩（带 0.6px 羽化），边缘精度取决于四角定位准确度。避免反光和复杂背景能明显改善。

**Q：拉正后反而变形了？**
A：关闭「自动拉正」。矩形检测在某些复杂背景上会误判，检测失败时会自动跳过，但误判成功时会拉歪。

**Q：能不能上架 App Store？**
A：可以，但需要 Apple Developer 账号、补充隐私清单（Privacy Manifest）、通过审核。当前工程是无签名的侧载版本。

**Q：能不能改成银行卡/社保卡/其他证件？**
A：当前用的是通用文档分割，对所有卡片类平面物体都有效。「自动拉正」的裁剪比例写的是身份证比例 `85.6 / 53.98`，在 `CardCutoutService.swift` 的 `targetRatio` 处可改。

---

## 项目结构

```
IDCardCutout/
├── IDCardCutout.xcodeproj/
│   ├── project.pbxproj                     Xcode 工程配置
│   └── xcshareddata/xcschemes/...          构建 scheme
├── IDCardCutout/
│   ├── IDCardCutoutApp.swift               App 入口
│   ├── ContentView.swift                   SwiftUI 界面
│   ├── CardCutoutService.swift             抠图核心（四角检测 / 多边形遮罩 / 透视校正）
│   ├── ImageTools.swift                    棋盘格 / 相册保存 / 相机 / 分享
│   ├── Info.plist                          权限与 App 配置
│   └── Assets.xcassets/                    图标与主题色
└── .github/workflows/build-ipa.yml         云端自动构建配置
```
