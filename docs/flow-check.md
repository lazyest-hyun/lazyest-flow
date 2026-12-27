# Flow 설치·입력 장치 점검

**공개 설치 파일 1.2.0 · 현재 소스 1.2.3**

## 설치 파일 받기

- [공개 릴리스 1.2.0](https://github.com/lazyest-hyun/lazyest-flow/releases/tag/v1.2.0): 서명·공증된 Apple Silicon용 PKG
- [PKG 직접 다운로드](https://github.com/lazyest-hyun/lazyest-flow/releases/download/v1.2.0/Lazyest-Flow-1.2.0-macOS.pkg) · [SHA-256 파일](https://github.com/lazyest-hyun/lazyest-flow/releases/download/v1.2.0/Lazyest-Flow-1.2.0-macOS.pkg.sha256)
- [소스에서 설치](../README.md#시작하기): 1.2.3의 기능이 필요한 경우

2026년 12월 27일에 실제 공개 릴리스의 PKG를 내려받아 확인했습니다. 506,508바이트이며, 체크섬이 일치하고 macOS Gatekeeper에서 Apple 공증된 Developer ID 패키지로 승인됐습니다. 포함된 앱은 버전 1.2.0, Apple Silicon(arm64), macOS 13.0 이상용입니다. 이 점검에서 앱을 설치하거나 실행하지는 않았습니다.

1.2.3 DMG는 과거 서명·공증 기록이 있지만 공개 릴리스에 올라와 있지 않습니다. 1.2.1 이후 앱 식별자가 변경되었으니, 이미 최신 소스 버전을 사용 중이라면 점검 목적으로 1.2.0을 덮어쓰지 마세요.

## Flow Check

[Flow Check HTML 다운로드](https://raw.githubusercontent.com/lazyest-hyun/lazyest-flow/main/docs/flow-check.html)

위 파일을 저장한 후 브라우저에서 열면 인터넷 연결 없이 두 가지를 확인할 수 있습니다.

1. 내려받은 PKG가 공개 릴리스와 같은 파일인지 SHA-256으로 비교
2. 마우스 스크롤 설정과 앱 상태에 맞춰 다음 확인 단계 선택

파일과 선택값은 브라우저 안에서만 처리합니다. 서버에 업로드하지 않으며 기기 이름, 일련번호, 로그인 정보가 필요하지 않습니다. HTML을 브라우저에서 직접 열지 못하는 경우 [저장소의 원본 파일](flow-check.html)에서 Download raw file을 선택하세요.

### 터미널에서도 확인하기

두 다운로드를 같은 폴더에 저장하고 해당 폴더에서 다음 명령을 실행하세요. 설치하지 않고 확인만 합니다.

```sh
shasum -a 256 -c Lazyest-Flow-1.2.0-macOS.pkg.sha256
pkgutil --check-signature Lazyest-Flow-1.2.0-macOS.pkg
spctl --assess --type install --verbose=4 Lazyest-Flow-1.2.0-macOS.pkg
```

기준 SHA-256:

```text
135762c3d57c941f0846cdee07f9c2762a4ce9b4865967e90054829f633b2282
```

첫 명령이 `OK`이고 Gatekeeper가 `accepted`를 반환하는지 확인하세요. SHA-256 비교는 파일 일치 여부를 확인하며 Apple 서명·공증 검사를 대신하지 않습니다. 둘 중 하나라도 다르면 설치를 멈추고 공개 릴리스에서 다시 다운로드하세요.

## 마우스 스크롤 방향이 바뀌지 않을 때

다음은 **현재 소스 1.2.3** 기준입니다. 실제 최신 소스의 입력 처리 코드에서 확인한 동작입니다. 1.2.0에는 같은 화면과 처리 규칙이 적용된다고 단정하지 않습니다.

| 입력 장치 화면의 상태 | 다음 확인 |
| --- | --- |
| 꺼짐 / Off | 외장 마우스 전체 설정과 장치별 반전 설정을 확인합니다. |
| 접근성 권한 미적용 / Accessibility permission not applied | macOS 시스템 설정의 개인정보 보호 및 보안 > 손쉬운 사용에서 현재 사용 중인 Flow 앱이 허용됐는지 확인합니다. |
| 스크롤 이벤트 감시 시작 실패 / Failed to start scroll event monitor | 권한 확인과는 다른 단계에서 발생한 상태입니다. 다른 스크롤 조정 앱이 있는지 확인하고, Flow를 정상 종료한 뒤 다시 실행하여 상태를 비교합니다. |
| 마우스별 설정 적용 중 / Per-device settings active | 이벤트 감시가 시작된 상태입니다. 실제 반전을 보장하지 않으므로 해당 장치의 분류와 반전 설정, 일반 스크롤 동작을 확인합니다. |

트랙패드와 가로 스크롤은 현재 소스에서 변경하지 않는 것이 정상입니다. Control 키를 누른 스크롤, 스크롤 제스처 및 관성 이벤트도 반전 대상에서 제외됩니다. 장치의 입력이 확인되지 않는 연속 스크롤은 트랙패드로 오인하지 않도록 반전하지 않습니다.

외장 마우스 세로 스크롤이라면 해당 장치에서 장치 유형 및 반전 설정을 확인하고 Finder의 긴 목록, 브라우저의 긴 페이지에서 별도로 테스트하세요. 연결을 다시 한 뒤에만 발생하는지, 한 앱에서만 발생하는지를 구분하면 원인을 좁힐 수 있습니다. 장치 분류를 직접 바꿀 때는 실제 마우스인지 확인하고, 트랙패드나 키보드는 마우스로 지정하지 마세요.

그래도 해결되지 않으면 [Flow Issues](https://github.com/lazyest-hyun/lazyest-flow/issues)에 앱 버전, 표시 상태, 세로/가로 스크롤, 발생 범위만 알려 주세요. 기기 일련번호, 계정명, 개인 경로, 접근성 권한 데이터베이스는 첨부하지 않아도 됩니다. 문제 제출은 사용자가 직접 선택합니다.

관련 소스: [스크롤 컨트롤러](https://github.com/lazyest-hyun/lazyest-flow/blob/b9c96163717ce873ed40462cf0cdb9858466cbd5/Sources/LazyestFlow/MouseScrollController.swift), [장치 분류](https://github.com/lazyest-hyun/lazyest-flow/blob/b9c96163717ce873ed40462cf0cdb9858466cbd5/Sources/LazyestFlow/InputDeviceInventory.swift), [스크롤 처리 규칙](https://github.com/lazyest-hyun/lazyest-flow/blob/b9c96163717ce873ed40462cf0cdb9858466cbd5/Sources/LazyestCore/WheelScrollPolicy.swift).
