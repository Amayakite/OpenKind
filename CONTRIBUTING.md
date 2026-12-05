# 开发说明

欢迎通过 issue 记录问题或提出建议。提交修改前请运行：

```sh
swift run OpenKindChecks
./scripts/build-app.sh
codesign --verify --deep --strict build/OpenKind.app "build/Install OpenKind.app"
```

- 不依赖界面的逻辑（目录、记录、备份、版本比较等）放在 `Sources/OpenKindCore`，并在 `Sources/OpenKindChecks` 中补充检查。
- 读写默认应用一律经过 `Sources/OpenKindApp/Model/Associations.swift`，写入经过 `AppModel` 的写入流程，这样每次更改都会重新核对当前状态、写入记录并可以撤销。
- 界面文字使用 `L("中文", "English")`，两种语言都要写。
- 涉及系统默认应用的修改，应在手动测试中记录测试的类型或协议、变更前后的应用，测试后用变更记录撤销或恢复备份。
- 不要提交个人路径、用户数据、凭据或签名证书。

发布流程见 [docs/RELEASING.md](docs/RELEASING.md)。
