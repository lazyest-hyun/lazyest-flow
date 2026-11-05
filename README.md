# Lazyest Flow

단축키, 입력 장치, 스크린샷과 잠자기를 한곳에서 관리하는 macOS 메뉴 막대 앱입니다. [Lazyest Setup](https://github.com/lazyest-hyun/lazyest-setup)과 독립적으로 사용할 수 있습니다.

![Flow 앱 단축키와 사이드바](docs/images/shortcuts.png)

실제 AppKit 설정 화면을 예시 데이터로 렌더링한 이미지입니다.

## 설치와 배포 상태

2026년 9월 7일 기준 **1.2.3 Apple Silicon DMG**의 Developer ID 서명, Apple 공증, 스테이플, Gatekeeper 검사와 설치 확인을 완료했습니다. 동일한 UI 소스에서 한국어·영어, 밝은·어두운 화면, 실제 860/997pt 너비의 UI 48개를 렌더링했고 단축키 편집 취소를 검사했습니다. 공개 GitHub Release에는 게시하지 않았으며, 공개 페이지에 남아 있는 PKG는 이전 버전입니다.

공개되면 DMG와 SHA-256 체크섬을 확인하고 앱을 `/Applications`로 옮겨 실행합니다. 지금 소스에서 설치하려면 다음 안내를 따릅니다.

## 시작하기

macOS 13 이상과 Xcode Command Line Tools의 Swift가 필요합니다. 저장소가 비공개인 동안에는 접근 권한이 있는 GitHub 계정으로 내려받아야 합니다.

```sh
git clone https://github.com/lazyest-hyun/lazyest-flow.git
cd lazyest-flow
./bootstrap.sh install
open "/Applications/Lazyest Flow.app"
```

Swift가 없다면 `xcode-select --install`로 Apple 개발 도구를 설치한 뒤 다시 실행하세요. Homebrew나 전체 Xcode는 필수가 아닙니다.

설치는 현재 소스를 새로 빌드하고 `/Applications/Lazyest Flow.app`에 검증한 앱을 교체합니다. 기존 설정과 로그인 자동 실행은 보존합니다. 새 설치에서는 모든 기능이 꺼져 있으며 앱 단축키도 비어 있습니다. 메뉴 막대에서 설정을 열고 필요한 기능만 켜세요.

설치 결과는 다음 명령으로 확인할 수 있습니다.

```sh
./bootstrap.sh audit
```

## 설정 화면

사이드바에서 작업, 화면, 시스템으로 나누어 필요한 기능을 찾습니다.

| 구분 | 설정 |
| --- | --- |
| 작업 | 앱 단축키, 입력 장치 |
| 화면 | 스크린샷, Dock |
| 시스템 | 잠자기, 일반 |

마지막으로 열었던 페이지와 창의 위치·크기를 기억합니다. 페이지를 바꿔도 제목과 첫 설정 카드의 위치는 유지됩니다. 관련 옵션은 같은 카드에 모으고 자세한 설명은 정보 아이콘의 툴팁에서 확인할 수 있습니다.

## 스크린샷

![Flow 스크린샷 설정](docs/images/screenshots.png)

`스크린샷을 클립보드로`를 켜면 다음처럼 동작합니다.

| 단축키 | 결과 |
| --- | --- |
| ⌘⇧3 | 전체 화면을 클립보드로 복사 |
| ⌘⇧4 | 선택한 영역 또는 창을 클립보드로 복사 |
| ⌃⌘⇧3 또는 ⌃⌘⇧4 | 선택한 폴더에 파일 저장, macOS 미리보기 사용 |
| ⌘⇧5 | macOS 스크린샷 도구 그대로 사용 |

단축키에서 손을 떼면 캡처가 시작됩니다. 영역 선택 취소는 Esc입니다. 파일 저장 위치는 macOS와 공유합니다. 클립보드와 파일을 동시에 저장하는 기능은 제공하지 않으며, 다른 앱의 클립보드 내용을 읽거나 보관하지 않습니다. 접근성 권한이 필요합니다.

## 잠자기

![Flow 잠자기 설정](docs/images/keep-awake.png)

`슬립모드 방지 사용`을 켜고 `전원`에서 `전원 연결 시만` 또는 `배터리 포함`을 선택합니다. 덮개를 연 상태의 유휴 잠자기 방지는 관리자 보조 도구 없이 작동하며, 외부 모니터 연결 여부와 관계없이 같은 정책을 사용합니다. 기존 설정은 유지됩니다.

- 배터리 포함을 선택해도 배터리 20% 이하, 잔량 확인 실패 또는 심한 발열 시 잠자기 방지를 중지합니다. 조건이 회복되면 다시 시작합니다.
- `지금 화면 끄기`는 macOS의 일반 화면 잠자기를 한 번 요청합니다. 화면을 계속 끄는 타이머나 검은 화면 덮개를 사용하지 않습니다. 실제 키보드·트랙패드·마우스로 다시 켤 수 있습니다.
- 원격 접속이나 원격 입력도 실제 화면을 켤 수 있습니다. 사무실 화면 비노출이나 프라이버시를 보장하지 않습니다. 기존 잠금·암호 설정을 유지하며, 화면 꺼짐과 잠금은 별개입니다.
- 유휴 잠자기 방지는 작업 유지에 필요한 기능이며 네트워크 연결이나 원격 도구의 지속 접속까지 보장하지 않습니다. 명시적인 시스템 잠자기·종료는 별개입니다.

**덮개 닫기**는 별도의 관리자 보조 도구가 필요합니다. `덮개용 보조 도구`에서 설치·승인을 요청할 수 있습니다. 미설치·통신 실패는 별도로 표시하며 덮개를 연 상태의 유휴 잠자기 방지를 중단하지 않습니다. `덮개를 닫으면 즉시 잠금`과 `macOS 한국어 입력 시 잠자기`의 기존 선택은 유지합니다. 한국어 입력 조건은 macOS 기본 입력 소스만 지원합니다.

보조 도구는 승인한 사용자와 코드 해시를 확인하고 배터리, 발열, 90초 통신 제한을 별도로 감시합니다. 재빌드한 앱은 새 코드 해시 승인이 필요합니다. 끄기·보호 조건·Flow 종료 시 일반 assertion을 해제하고 덮개 설정을 복원합니다. 실행 중이던 helper 요청의 늦은 응답 뒤에도 복원을 직렬로 요청합니다. 통신 실패 시에는 복원 성공을 단정하지 않으며 보조 도구의 통신 제한에 따른 복원이 필요할 수 있습니다. 덮개 제어는 한 앱에서 관리하세요.

검증 절차와 MacBook 실기기 행렬은 [잠자기 검사 안내](docs/keep-awake-validation.md)를 참고하세요.

## 입력 장치와 단축키

![Flow 입력 장치 설정](docs/images/input-devices.png)

외장 마우스는 장치별 스크롤 방향을 선택합니다. 내장 트랙패드와 Magic Trackpad의 스크롤은 유지합니다. 복합 USB 리시버는 실제 입력을 관찰해 분류하며 필요하면 장치 종류를 직접 선택할 수 있습니다.

마우스와 키보드 카드는 위쪽에 장치명과 상태를, 아래쪽에 스크롤 방향 또는 키 배열을 표시합니다. 장치 종류 메뉴는 각 카드의 오른쪽 위에 있습니다.

키보드의 Windows → Mac 조작키 변환에는 [Karabiner-Elements](https://karabiner-elements.pqrs.org/)가 필요합니다. Flow가 만든 장치별 매핑만 초기화하며 기존 사용자 매핑과 충돌하면 적용을 중단합니다. F18 한/영 전환 규칙은 Setup 또는 Karabiner에서 설정합니다.

앱 단축키는 등록한 앱을 열거나 숨깁니다. 전체 기능을 껐다 켜도 앱별 선택은 유지됩니다. `등록 앱 모두 숨기기`에는 기본 단축키가 없으므로 원하는 키를 직접 지정하세요.

저장한 단축키는 `⌘⌥S`처럼 기호로 표시합니다. 편집 중 Esc를 누르거나 다른 페이지·앱으로 이동하면 입력을 취소하고 기존 단축키를 유지합니다.

## 권한과 업데이트

| 기능 | 필요한 설정 |
| --- | --- |
| 로그인 자동 실행 | 일반 설정에서 선택, macOS 로그인 항목 승인 |
| 스크린샷, 스크롤 반전, 덮개 잠금, Dock 고정 | 시스템 설정의 손쉬운 사용 |
| 덮개 잠자기 방지 | 전원 보조 도구 관리자 인증 |
| 키보드 조작키 변환 | Karabiner-Elements 설치 및 권한 |

1.2.1부터 앱 식별자는 `com.lazyest.flow`입니다. 소스 설치는 이전 설정과 로그인 항목을 이전합니다. 이전 버전에서 앱을 직접 교체하거나 PKG로 업데이트했다면 일반 설정의 `로그인 시 자동 실행`을 한 번 확인하세요. 이후 선택은 저장하여 업데이트 후 복구합니다. 접근성 권한은 새 앱에 다시 허용해야 할 수 있습니다. 이전 식별자는 설치 이전 및 정리에만 사용합니다.

설정은 `~/Library/Application Support/Lazyest Flow/`에 저장됩니다. `일반 > Flow 제거`에서 앱과 보조 도구를 제거하고 설정, Dock 반응, 스크린샷 위치, 키보드 매핑의 초기화 범위를 선택할 수 있습니다.

## 개발 및 검증

```sh
./scripts/check.sh
./bootstrap.sh build
./scripts/package-app.sh "$PWD/dist/Lazyest Flow.app"
.build/release/LazyestFlow --render-previews /tmp/lazyest-flow-previews ko
```

`--render-previews`는 실제 AppKit 설정 UI를 예시 데이터로 그립니다. 앱을 띄우거나 입력, 전원, 클립보드 설정을 변경하지 않습니다. 문서의 이미지는 이 모드로 생성한 예시이며 개인 장치명이나 사용자 경로가 없습니다. 실제 덮개 닫기, 잠금, 화면 캡처와 외장 장치 동작은 사용하는 Mac에서 별도로 확인해야 합니다.

렌더링은 페이지 간 제목, 설명, 본문, 카드와 사이드바 위치를 비교하고 `page-layout.json`에 실제 좌표를 기록합니다. 범위와 결과는 [UI 정렬 검토](docs/ui-layout-review.md)를 참고하세요.

로컬 빌드는 기본적으로 ad-hoc 서명합니다. 별도 인증서를 쓰려면 `LAZYEST_CODESIGN_IDENTITY`를 지정하세요. 명시한 인증서를 사용할 수 없으면 기존 앱을 보존하고 설치를 중단합니다.

```sh
LAZYEST_CODESIGN_IDENTITY="Your Code Signing Identity" ./bootstrap.sh install
```

## 배포 패키지

현재 배포 경로는 아래 `DMG 패키지`입니다. 별도 PKG가 필요한 배포자는 Developer ID Application 및 Installer 인증서와 공증 프로필을 준비해 아래 선택 절차를 사용합니다. 값은 저장소에 기록하지 않습니다.

```sh
LAZYEST_CODESIGN_IDENTITY="Developer ID Application: ..." \
LAZYEST_INSTALLER_IDENTITY="Developer ID Installer: ..." \
LAZYEST_TEAM_ID="..." \
LAZYEST_NOTARY_PROFILE="lazyest-notary" \
./scripts/package-macos-release.sh
```

`--preflight`를 붙이면 준비 상태만 확인합니다. 완료 시 `dist/Lazyest-Flow-<version>-macOS.pkg`와 SHA-256 파일이 생성됩니다. 이 명령은 GitHub에 게시하거나 App Store에 제출하지 않습니다. 소스 빌드 성공과 Apple 서명, 공증, 실제 사용 검증은 각각 확인해야 합니다.

## 로그인 편의 설정

Flow의 **로그인 편의 설정**에서 Mac 시작 시 자동 로그인과 잠자기·화면 보호기·화면 꺼짐 후 암호 요구 설정을 각각 안내합니다. **로그인 시 자동 실행**은 로그인한 뒤 Flow를 실행하는 기존 기능입니다.

- 시작 시 자동 로그인: 시스템 설정 → 사용자 및 그룹 → 다음으로 자동 로그인.
- 잠자기·화면 보호기·화면 꺼짐 후 암호 요구 시간: 시스템 설정 → 잠금 화면.
- Flow는 시작 시 자동 로그인과 잠자기·화면 보호기·화면 꺼짐 후 암호 요구 시간의 변경할 값을 선택하고 계획을 확인하는 화면을 제공합니다. **실제 적용은 시스템 인증·암호 전달 방식 미검증으로 차단되어 있으며, 이 선택은 설정을 저장하거나 바꾸지 않습니다.** 지금 실제 변경하려면 시스템 설정을 이용하세요. Flow는 시스템 설정 앱을 열고 이동 경로를 안내합니다. 공개 API로 보장되지 않는 개별 화면 링크는 사용하지 않습니다. 앱을 열지 못하면 Apple 메뉴에서 직접 여는 경로를 표시합니다.
- FileVault 상태만 `/usr/bin/fdesetup isactive`로 관리자 권한 없이 조회합니다. 설치된 Apple `fdesetup(8)` 매뉴얼의 `true`/종료 코드 0, `false`/종료 코드 1 조합만 확인된 상태로 취급합니다. 실행 실패, 권한 거부, 예상 밖 출력, 3초 시간 초과는 **확인할 수 없음**입니다.
- 현재 macOS의 도움말에서 `sysadminctl -autologin`과 `-screenLock` 계약을 확인하면, 해당 `status` 형식만 관리자 권한 없이 조회합니다. 작업 전·인증 후·적용 후 재확인 경로는 UI 캐시를 사용하지 않고 콘솔 사용자, 도움말, FileVault, 두 설정 상태를 매번 새로 읽습니다. 오류 뒤에 `OFF`가 나와도 미확인으로 처리하며, 종료 코드만으로 성공을 판정하지 않습니다. 최초 지원 OS 버전은 확인되지 않아 로컬 도움말을 검사하고 계약이 다르면 미지원으로 처리합니다.
- FileVault가 꺼져 있어도 자동 로그인 가능 여부를 확정하지 않습니다. 조직의 관리 정책과 Apple 계정 암호 사용 등 나머지 조건은 시스템 설정에서 확인해야 합니다.

암호 없이 접근하도록 설정하면 이 Mac을 사용할 수 있는 다른 사람도 계정의 파일과 앱에 접근할 수 있습니다. 실제 변경과 인증은 사용자가 macOS에서 직접 진행합니다. Flow는 FileVault·계정·암호·잠금 설정을 변경하거나 로그인 암호를 읽고 저장하지 않습니다. FileVault로 암호화된 Mac의 전원을 켤 때는 인증이 필요합니다. 시작 시 자동 로그인은 로그아웃·사용자 전환·수동 잠금에 적용되지 않습니다.

기준: [Apple 자동 로그인 안내](https://support.apple.com/ko-kr/102316). FileVault 판단은 `LazyestCore/AutomaticLoginPolicy.swift`, 변경 계획·상태 파서·확인/인증/적용/재조회 상태 머신은 `LazyestCore/LoginSecurityControl.swift`에 분리해 두었습니다. `LoginSecurityStatusReader.swift`의 실제 실행 경로는 읽기 전용 명령 4종만 허용합니다: `/usr/sbin/sysadminctl -help`, `/usr/sbin/sysadminctl -autologin status`, `/usr/sbin/sysadminctl -screenLock status`, `/usr/bin/fdesetup isactive`. 프로덕션 변경 실행기는 항상 차단되며 전원 보조 도구와 연결되지 않습니다. 모의 실행기 테스트는 실제 명령 없이 취소·거부·계정 변경·실패·시간 초과·재조회 불일치를 검사합니다.

로그인 변경 계획의 작업 사용자와 영향받는 계정은 구분합니다. 자동 로그인 끄기는 사용자 이름 인수 없이 Mac 전체의 자동 로그인을 바꾸므로, 실제 자동 로그인 계정이 확인되면 그 계정을 표시하고 조회 실패 시 미확인으로 표시합니다. 암호 프롬프트 선언이 없거나 달라지면 상태 조회와 자동 로그인 끄기 지원을 유지하되, 암호가 필요한 자동 로그인 켜기·암호 요구 시간 변경 계획은 차단합니다.

## 보안 및 라이선스

취약점은 [보안 정책](SECURITY.md)의 비공개 제보 경로를 이용해 주세요. [The Unlicense](UNLICENSE)를 따릅니다.

### DMG 패키지

현재 배포 형식은 DMG입니다. Developer ID Application으로 서명한 앱을 준비하면 Installer 인증서 없이 패키징할 수 있습니다. 이 명령은 앱과 DMG를 각각 Apple에 공증하고 Gatekeeper 검사를 통과한 파일 및 상대 경로 SHA-256 체크섬을 남깁니다. 공개 업로드는 수행하지 않습니다.

```sh
LAZYEST_CODESIGN_IDENTITY="Developer ID Application: <publisher> (<team-id>)" \
LAZYEST_NOTARY_PROFILE="lazyest-notary" \
scripts/package-dmg.sh "$PWD/dist/Lazyest Flow.app" "$PWD/dist/Lazyest-Flow-macOS.dmg"
```

DMG를 열고 앱을 Applications로 옮긴 뒤 `/Applications`의 앱을 실행합니다. 현재 검증한 1.2.3 DMG는 Apple Silicon용입니다. 다른 CPU용 배포를 추가하려면 해당 빌드와 실행을 별도로 검증해야 합니다. 소스 변경 후에는 앱을 다시 빌드하고 서명해야 합니다.
