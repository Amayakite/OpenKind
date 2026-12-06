# 构建与发布

OpenKind 用 GitHub Actions 做两件事：

- `.github/workflows/ci.yml`：每次 push 和 pull request 都运行核心检查，构建通用版 OpenKind.app 与“Install OpenKind.app”，验证架构和签名，并用 `dry-run` 打包，上传 7 天的构建产物。
- `.github/workflows/release.yml`：推送 `v*` 标签后重新构建、打包，生成 `SHA256SUMS.txt`，以 `CHANGELOG.md` 中对应小节为说明创建或更新 GitHub Release。

## 版本号

仓库根目录的 [`VERSION`](../VERSION) 是唯一来源，格式为 `X.Y.Z`。`scripts/build-app.sh` 用它写入两个应用的 `CFBundleShortVersionString`；`CFBundleVersion` 默认取提交数，发布时取工作流运行编号。

标签去掉 `v` 和预发布后缀后必须等于 `VERSION`，否则发布会在构建前失败：

| VERSION | 合法标签 |
| --- | --- |
| `0.7.0` | `v0.7.0`、`v0.7.0-beta.1` |

带后缀的标签会发布为预发布版本，不会成为 Latest，也不会被应用内更新提供给用户。

## 正常发布

1. 修改 `VERSION`。
2. 在 [`CHANGELOG.md`](../CHANGELOG.md) 顶部写好 `## [X.Y.Z] - YYYY-MM-DD` 小节，并更新文末的比较链接。
3. 本机验证：

   ```sh
   swift run OpenKindChecks
   OPENKIND_UNIVERSAL=1 ./scripts/build-app.sh
   ./scripts/package-release.sh dry-run
   ```

4. 合并到 main 后打标签：

   ```sh
   git switch main
   git pull --ff-only
   git tag -a vX.Y.Z -m "OpenKind X.Y.Z"
   git push origin vX.Y.Z
   ```

5. 在 Actions → Release 确认成功，Release 页面应有 DMG、ZIP 和 `SHA256SUMS.txt`。

不要移动或复用已经发布的标签。需要重新上传时，在 Actions → Release → Run workflow 填入已存在的标签：工作流会 checkout 该标签重新构建，覆盖上传文件并更新说明，不会重复创建 Release。

## 产物

- `OpenKind-vX.Y.Z-macOS-universal.dmg`：卷名“Install OpenKind”，只包含“Install OpenKind.app”。安装程序的 Payload 位于 `Install OpenKind.app/Contents/Resources/Payload/OpenKind.app`。
- `OpenKind-vX.Y.Z-macOS-universal.zip`：单独的 OpenKind.app。
- `SHA256SUMS.txt`：上面两个文件的 SHA-256。

## 应用内更新如何工作

1. OpenKind 读取 `https://api.github.com/repos/Amayakite/OpenKind/releases/latest`，忽略草稿和预发布，优先选择文件名含 `universal` 的 DMG。
2. 下载 `SHA256SUMS.txt` 和 DMG，校验 SHA-256。缺少校验文件或不一致时不会安装。
3. 以只读方式挂载 DMG，确认安装程序的 bundle identifier 为 `local.default-app-manager.installer`，Payload 为 `local.default-app-manager` 且版本与 Release 一致。
4. 打开安装程序，并通过环境变量传入要替换的那份 OpenKind、挂载点和临时文件夹。安装程序先复制新版本，再退出旧版本并原位替换；失败时恢复旧版本。完成后重新打开 OpenKind，卸载 DMG，删除临时文件夹。

因此发布时**不要改变**：DMG 中的安装程序名称和标识符、Payload 路径、`SHA256SUMS.txt` 文件名，以及资产名中的 `universal`。

### 本机测试更新

用环境变量把更新源指向本地 JSON（格式与 GitHub API 相同），并指定要替换的测试副本：

```sh
OPENKIND_UPDATE_FEED=/path/to/latest.json \
OPENKIND_INSTALL_TARGET=/tmp/OpenKind-test/OpenKind.app \
  /tmp/OpenKind-test/OpenKind.app/Contents/MacOS/OpenKind
```

JSON 中 DMG 和 `SHA256SUMS.txt` 的 `browser_download_url` 可以是本地 HTTP 服务（如 `python3 -m http.server`）的地址。JSON 可以是单个 release（`releases/latest` 的格式），也可以是 release 数组（`releases` 列表的格式）；数组时取最新的可用版本，打开“接收测试版”后预发布版本也算在内。

“接收测试版”关闭时，OpenKind 读取 `releases/latest`，GitHub 不会在其中返回预发布版本；打开后读取最近 20 个 release，取其中版本号最高、带 DMG 的一个。

## 签名与公证

构建默认使用临时签名（`OPENKIND_SIGN_IDENTITY=-`），**没有 Developer ID 签名和 Apple 公证**，首次打开需要用户确认。设置 `OPENKIND_SIGN_IDENTITY` 为 Developer ID Application 证书名称后，`build-app.sh` 会启用 hardened runtime 和时间戳签名；公证还需另行配置 App Store Connect 凭据，本项目目前没有这些密钥。

GitHub 托管的 `macos-15` runner 是 Apple 芯片；通用二进制通过分别为 `arm64` 和 `x86_64` 构建再用 `lipo` 合并得到。
