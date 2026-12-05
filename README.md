# Tactical ROF Simulator (銃器発射速度シミュレーター)

銃器の発射速度（RPM: Rounds Per Minute）、マガジン容量、リロード時間、発射モード（フルオート・3点バースト・セミオート）、および連射に伴うリコイル集弾拡散をリアルタイムでシミュレーションするマルチプラットフォーム・アプリケーションです[cite: 1, 2, 3]。

Web（HTML/JavaScript + Web Audio API）、Go（ターミナル TUI）、Swift（macOS / iOS SwiftUI）の3環境で同一のシミュレーションモデルを実装しています[cite: 1, 2, 3]。

---

## 主な機能

* **銃器プリセット切替**: 代表的な4種類の銃器スペックをワンクリック／ワンキーでロード可能[cite: 1, 2, 3]
  * **M4A1**: 800 RPM / 装弾数 30発 / リロード 2.0秒[cite: 1, 2, 3]
  * **AK-47**: 600 RPM / 装弾数 30発 / リロード 2.5秒[cite: 1, 2, 3]
  * **MP5**: 800 RPM / 装弾数 30発 / リロード 1.8秒[cite: 1, 2, 3]
  * **MG42**: 1200 RPM / 装弾数 100発 / リロード 4.0秒[cite: 1, 2, 3]
* **発射モードセレクター**: `FULL AUTO`（フルオート）、`3-BURST`（3点バースト）、`SEMI-AUTO`（セミオート）の切り替えに対応[cite: 1, 2, 3]。
* **高精度な発射間隔制御**: デルタタイム（経過時間）計算とクールダウン余剰時間の持ち越しにより、高RPM設定時やフレームレート変動下でも正確な発射レートを維持[cite: 1, 2, 3]。
* **リコイル・集弾拡散シミュレーション**: 連射によるリコイル熱量（Recoil Heat）の上昇と自然減衰を計算し、ターゲット上の着弾分布をリアルタイムに描画[cite: 1, 2, 3]。
* **リアルタイム統計（Telemetry）**: 理論RPS（毎秒発射数）、リロード時間を含めた実効RPM（Effective RPM）、総発射弾数、経過時間を計測[cite: 1, 2, 3]。

---

## 各プラットフォームの仕様と実行方法

### 1. Web版 (`Firearm Rate of Fire Simulator.html`)
ブラウザ単体で動作するタクティカルUI版です。Web Audio API による合成発射音・リロード音や、マズルフラッシュ演出を備えています[cite: 3]。

* **実行方法**: `Firearm Rate of Fire Simulator.html` をモダンブラウザ（Chrome, Safari, Edge, Firefox）で直接開きます[cite: 3]。
* **操作方法**:
  * **トリガーボタン長押し** または **`Space` キー長押し**: 射撃[cite: 3]
  * **`R` キー** または **リロードボタン**: 手動リロード（残弾0時は自動リロード）[cite: 3]
  * **左パネル**: プリセット選択、RPM・マガジン容量・リロード時間のスライダー調整、発射モード切替[cite: 3]

---

### 2. Go版 (`Firearm Rate of Fire Simulator.go`)
外部ライブラリに依存せず、Go標準ライブラリのみで動作するリアルタイムTUI（テキストベースUI）版です[cite: 2]。

* **動作環境**: Go 1.18 以上
* **実行方法**:
  ```bash
  go run "Firearm Rate of Fire Simulator.go"
操作コマンド（文字入力後に Enter で確定）:
f : 連射トリガーのロック ON / OFF 切替
s : 単発 / 1バースト発射
r : リロード
m : 発射モード切替（FULL AUTO → 3-BURST → SEMI-AUTO）
+ / - : RPM を ±50 調整
1 〜 4 : プリセット切替（1: M4A1, 2: AK-47, 3: MP5, 4: MG42）
q : シミュレーター終了
3. Swift版 (ContentView.swift)
SwiftUI の TimelineView と Canvas を用いた macOS / iOS 向けネイティブGUI版です。
動作環境: Xcode 15 以上（macOS 13+ / iOS 16+）
実行方法:
Xcode で新規 App プロジェクト（Interface: SwiftUI, Language: Swift）を作成します。
生成された ContentView.swift の内容を本リポジトリの Swift コードに置き換えます。
ビルド＆実行（Cmd + R）します。
操作方法:
HOLD TO FIRE ボタン長押し: 射撃
RELOAD / RESET: 手動リロード / 統計リセット
左パネル: プリセット選択、RPM・マガジン容量・リロード時間のスライダー調整、発射モード切替
ファイル構成
.
├── README.md
├── Firearm Rate of Fire Simulator.html   # Webブラウザ版 (HTML/CSS/JS + Web Audio API)
├── Firearm Rate of Fire Simulator.go     # Go言語 ターミナルTUI版
└── ContentView.swift                     # Swift / SwiftUI GUI版 (macOS / iOS)
必要であれば、そのままダウンロードできるファイル形式（`README.md`）として生成することも可能です。ご希望の場合はお知らせください。
