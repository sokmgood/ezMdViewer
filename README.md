# hangsang md viewer

macOS와 Windows에서 바로 실행할 수 있는 Flutter 기반 Markdown 뷰어·편집기입니다.

## 다운로드

| 운영체제 | 실행 방법 |
| --- | --- |
| macOS | [hangsangviewer-macOS.zip](https://github.com/sokmgood/ezMdViewer/releases/latest/download/hangsangviewer-macOS.zip)을 풀고 `hangsangviewer.app`을 엽니다. |
| Windows x64 | [hangsangviewer-Windows-x64.zip](https://github.com/sokmgood/ezMdViewer/releases/latest/download/hangsangviewer-Windows-x64.zip)을 모두 풀고 `hangsangviewer.exe`를 실행합니다. 같은 폴더의 DLL과 `data` 폴더가 필요합니다. |

배포 파일은 [GitHub Releases](https://github.com/sokmgood/ezMdViewer/releases)에서 받으세요. macOS 빌드는 Apple 공증 없이 배포됩니다. Windows 빌드는 서명 없이 배포됩니다.

## 사용법

- Finder나 Windows 파일 탐색기에서 Markdown 파일을 앱 창에 끌어다 놓아 열 수 있습니다. 여러 파일을 놓으면 첫 번째 Markdown 파일을 엽니다.
- 왼쪽 파일 탐색기에서 폴더를 선택하고 **바로가기**의 **+**를 누르면 해당 폴더가 바로 등록됩니다. 이름을 누르면 탐색기에서 해당 폴더가 펼쳐지고, **×**로 등록을 해제할 수 있습니다. 바로가기 목록은 앱을 다시 열어도 유지됩니다.
- **파일 열기**로 문서를 선택하면 왼쪽 파일 탐색기가 해당 폴더까지 펼쳐집니다. 탐색기를 새로 고침하면 현재 펼친 폴더와 탐색 위치가 유지됩니다. macOS Finder의 **다음으로 열기**에서도 열 수 있습니다. Windows에서는 Markdown 파일 경로를 실행 인자로 전달할 수 있습니다.
- **미리보기**에서 Markdown 문서, 표, 체크리스트, 코드, 이미지를 볼 수 있습니다. `[음원 듣기](audio/recording.mp3)`처럼 연결한 로컬 음원이나 직접 연결된 웹 음원은 미리보기 안에서 재생하고 일시정지할 수 있습니다. 파일 확장자가 없는 직접 음원 URL에는 `#audio`를 붙여 주세요. 일반 웹 페이지 링크는 기본 브라우저에서 열립니다.
- **그냥 수정**에서는 제목, 굵게, 기울임, 취소선, 링크, 목록, 체크리스트, 인용문, 인라인 코드, 코드 블록을 편집할 수 있습니다. 표, 이미지, HTML이나 복합 서식 등 변환 중 문서 구조가 달라지는 경우에는 미리보기가 표시되며 **코드 수정**에서 편집할 수 있습니다.
- **저장**은 현재 파일에 UTF-8로 기록합니다. **PDF 내보내기**에는 현재 편집 내용이 반영되며 보고서에 상대 경로로 연결된 PNG·JPEG·SVG 그래프를 포함합니다.
- 열기와 저장의 단축키는 macOS에서 `⌘O` / `⌘S`, Windows에서 `Ctrl+O` / `Ctrl+S`입니다. 상단에서 파스텔 그라데이션이 적용된 화이트와 다크 테마를 전환할 수 있습니다.

## 빌드

Flutter 3.47.2를 사용합니다. macOS는 Xcode, Windows는 Visual Studio의 **Desktop development with C++** 워크로드가 필요합니다.

```sh
flutter pub get
flutter analyze
flutter test
```

macOS에서 `flutter build macos --release`, Windows에서 `flutter build windows --release`를 실행합니다. GitHub Actions는 `v*` 태그에 두 실행 파일을 ZIP으로 배포합니다.

PDF에 포함된 나눔고딕은 SIL Open Font License 1.1로 배포됩니다. [글꼴 라이선스](assets/NanumGothic-OFL.txt)
