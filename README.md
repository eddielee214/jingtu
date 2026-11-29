<p align="center">
  <img src="docs/icon.png" width="96" height="96" alt="净图图标：取景框里三行字，中间一行被琥珀色遮挡条盖住">
</p>

<h1 align="center">净图</h1>

<p align="center">
  在 iPhone 本机识别截图和照片里的验证码、证件号、银行卡、密钥等敏感信息，一键遮住再分享<br>
  不联网 · 不注册 · 免费无广告
</p>

<p align="center">
  <a href="https://github.com/eddielee214/jingtu/releases/latest"><img src="https://img.shields.io/github/v/release/eddielee214/jingtu?label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC" alt="最新版本"></a>
  <img src="https://img.shields.io/badge/iOS-17.6%2B-lightgrey" alt="需要 iOS 17.6 或更新">
</p>

<p align="center">
  <img src="docs/screenshots/home.png" width="240" alt="首页：选择照片、拍照、文件、粘贴四个入口，下方是本地处理说明">
  <img src="docs/screenshots/detect.png" width="240" alt="识别结果：短信截图里的五个验证码各自被框出，句子其余部分不框">
  <img src="docs/screenshots/redacted.png" width="240" alt="一键打码后：手机号、邮箱、身份证、银行卡和验证码都被黑色块遮住，房间号和时间保持原样">
</p>

## 为什么用它

发截图之前手动涂抹，容易漏掉角落里的手机号，也容易把整句话都涂黑；把图片传到在线打码网站，等于先把隐私交给了别人

净图的做法是

- **在本机识别**：用 iOS 自带的 Vision 做文字识别、人脸和二维码检测，代码里没有任何网络请求
- **只遮该遮的部分**：按字符定位，「您的验证码为 826491」只遮 826491，前面的字不动
- **验证码单独判断**：不是看到 4 到 8 位数字就遮，而是结合「验证码 / OTP / code is」这类关键词、上下文、字号和排版打分，日期、时间、订单号、金额、邮编、房间号不会被当成验证码
- **拿不准就交给你**：低置信度的结果标成「待确认」，一键打码不会自动勾上，由你逐项决定

## 能识别什么

| 类别 | 内容 | 怎么判断 |
| --- | --- | --- |
| 验证码 | 短信 / 邮箱验证码、登录码、动态口令、身份验证器里的 2FA 码、备用码、取件码 | 关键词距离、上下文、单独成行的大号数字、反向特征(日期、金额等) |
| 密码与密钥 | 密码、API Key、Access Token、Bearer、JWT、Cookie、私钥 | 常见密钥前缀、标签加值、随机度 |
| 身份信息 | 姓名、身份证号、护照号、出生日期 | 身份证校验位、标签、系统本地实体识别(只作为待确认) |
| 联系方式 | 手机号、座机、邮箱、地址、社交账号 | 号段格式、邮箱格式、地址关键词和门牌号 |
| 金融信息 | 银行卡号、CVV、有效期、账户号、IBAN | Luhn 校验、IBAN 校验、标签 |
| 网络地址 | IPv4、IPv6、MAC | 按协议格式解析，排除版本号和时间 |
| 其他 | 快递单号、车牌、二维码、条形码、人脸、自定义关键词 | 格式加标签、图像检测 |

文字识别支持简体中文、繁体中文和英文，每一类都可以在设置里单独关掉

## 打码和编辑

<p align="center">
  <img src="docs/screenshots/review.png" width="240" alt="识别结果列表：按类别分组，每项有开关，待确认的排在最前">
  <img src="docs/screenshots/effects.png" width="240" alt="深色模式下的效果面板：纯色、马赛克、模糊三种效果和遮挡颜色">
  <img src="docs/screenshots/dark.png" width="240" alt="深色模式下的编辑器：密钥和 IP 被遮住，一处可能的 IPv6 地址标为待确认">
</p>

- 纯色、马赛克、高斯模糊三种效果，可调强度和颜色
- 框选、画笔、拖动、拖角调大小、长按菜单、删除、撤销重做、一键清空
- 双指缩放和拖动图片，框始终和原图对齐
- 随时切换看原图对比
- 一次最多选 20 张，批量一键打码、批量导出

> [!WARNING]
> 马赛克和模糊并不等于不可恢复，强度低时可能被还原
> 密码、验证码、证件号、银行卡、API Key 这类高风险信息，净图默认用纯色遮挡

## 导出

- 保存到相册、直接拷贝(粘贴到聊天里就是打码后的图)、系统分享，支持 PNG 和 JPG
- 按原图分辨率重新生成，打码合进像素，不是叠在上面的一层
- 不带 GPS 位置、拍摄时间、设备型号等元数据
- 原图不会被修改，只申请「添加照片」权限，不读取相册

## 它不做什么

- 没有系统照片的「分享扩展」，可以从相册选图，也可以在「文件」、微信等 App 里用「用其他应用打开」把图片交给净图
- 不处理视频，不处理 PDF
- 不保证识别出所有敏感信息，导出前请自己看一遍，特别是手写字、艺术字和很小的字
- 不保存历史记录，关掉图片后原图和识别出的文字都不会留下

## 安装

Releases 里有两个 ipa，按系统选

- iOS 17.6 及以上：`Jingtu-<版本>-iOS17-unsigned.ipa`
- iOS 16(比如巨魔商店)：`Jingtu-<版本>-iOS16-unsigned.ipa`，代码在 [ios16-support](https://github.com/eddielee214/jingtu/tree/ios16-support) 分支

> [!NOTE]
> [Releases](https://github.com/eddielee214/jingtu/releases/latest) 里的 ipa 没有签名，需要先用你自己的证书签名再安装，例如 Xcode、AltStore、Sideloadly

## 从源码编译

需要 Xcode 26 或更新(项目用到了 Swift 6.2 的 `@concurrent`)

1. 用 Xcode 打开 `Jingtu.xcodeproj`
2. 在 Signing & Capabilities 里选择自己的开发团队，必要时改一个自己的 Bundle ID
3. 选择真机运行

Debug 版带一套自测：在 Scheme 的启动参数里加 `-JingtuSelfTest`，App 会用虚构的示例截图跑完整识别流程，检查每处敏感信息的识别结果、框的位置是否准确、日期订单号等有没有被误判，以及导出图片的像素和元数据，结果打印在 Xcode 控制台

## 项目状态

1.0.0 是第一个版本，个人维护

## 作者

[eddielee214](https://github.com/eddielee214)
