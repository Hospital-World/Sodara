# Sodara 发布流程

## 候选版

在 Apple Silicon 构建机上按 [README](../README.md) 准备工具链。用 scripts/plist.py 维护应用版本、递增构建号与候选标记。转正式版时移除 SodaraReleaseChannel，同步更新关于页、说明和变更日志。每个候选版本使用独立的工程外目录。

```sh
export SODARA_BUILD="$HOME/Library/Caches/SodaraBuild-1.0.0-rc.1"
unset SODARA_SIGN_IDENTITY SODARA_NOTARY_PROFILE
python3 -m venv "$SODARA_BUILD/packaging-env"
source "$SODARA_BUILD/packaging-env/bin/activate"
python3 -m pip install -r scripts/dmg-requirements.txt Pillow
./scripts/build.sh
python3 scripts/fixtures.py
./scripts/smoke.sh --review
python3 scripts/fetch-model.py tiny medium enhanced
./scripts/smoke.sh --windows --models
./scripts/dmg.sh
```

首次构建及补充模型需要联网。测试使用合成文件，默认禁止测试进程出站联网。另在独立账户用 --network 测试下载、换源与恢复。不得把真实文档、测试截图、缓存、凭据和签名私钥放入工程或发布包。

普通打包始终生成 -local.dmg 与校验文件，不提交公证。scripts/verify-release.py 检查应用标识、签名完整性、架构、最低系统版本、动态依赖、文件清单、Small 哈希和随包许可。临时签名包可供本机验收。开发者预览版使用同一构建，须在说明中明确签名状态和 Gatekeeper 限制。

## GitHub 开发者预览版

对照构建号与源码提交，使用标签 `v1.0.0-rc.1` 创建预发布。将新版安装包另存为 `Sodara-1.0.0-rc.1-arm64-preview.dmg`，用新文件名生成 .sha256，再校验。仅将 DMG 和对应的校验文件作为二进制发布附件。源码使用对应标签。不要将安装包、模型缓存、原始测试文件或发布机信息提交到仓库。确认发布页明确标注临时签名和未公证，使用带下载隔离标记的文件在其他 Mac 上验证安装。

## 可选的 Developer ID 正式分发

1. 确认分发主体、支持渠道、隐私说明及第三方许可。若开放源码，单独确认项目许可。冻结源码快照，留存构建号和校验值。
2. 在发布机钥匙串准备 Developer ID Application 身份及对应私钥，用 notarytool 配置专用凭据。参阅 [Apple 公证说明](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。签名身份与配置名称通过环境变量提供。
3. 在新构建目录设置 SODARA_SIGN_IDENTITY，重新执行 ./scripts/build.sh 和上方回归测试。执行以下离线检查，核实签名团队、时间戳与强化运行时。临时签名必须被拒绝。

```sh
python3 scripts/verify-release.py "$SODARA_BUILD/dist/Sodara.app" --distribution
codesign -dv --verbose=4 "$SODARA_BUILD/dist/Sodara.app"
```

4. 仅获准向 Apple 提交时设置 SODARA_NOTARY_PROFILE，运行 ./scripts/dmg.sh --notarize。该命令会上传签名 DMG，等待结果、装订并验证票据、执行系统策略检查，然后生成 SHA-256。失败时保留诊断信息，停止分发。
5. 在 dist 目录执行 shasum -a 256 -c 对应的 .sha256 文件。使用带下载隔离标记的正式候选包，在无开发依赖、无模型缓存的 Mac 上测试 Gatekeeper、拖放安装、断网冷启动、Small 识别和首次测速。覆盖最低支持系统与当前系统。
6. 在单独账户验收旧版升级，先导出会话，再核对偏好、已下载模型和单实例行为。验证取消、增强失败回退、批量导出与目录结构。回退前导出工作，保留已验证的上一版本和校验值。
7. 对照版本、哈希、说明和实际验收结果，只分发通过检查的原始文件。任何二进制改动都须重新签名、公证和验收。
