; Bộ cài app NeoBusiness mới (Flutter) cho Windows. CI dựng: iscc /DAppVer=x.y.z neobusiness.iss
; Cài riêng cho người dùng, không cần quyền quản trị. Cố ý KHÁC app Electron cũ (thư mục, AppId, tên exe, lối tắt)
; để hai app chạy song song; người dùng tự gỡ app cũ khi muốn. Không đụng %LOCALAPPDATA%\BexBusiness\data.
#ifndef AppVer
  #error Thiếu /DAppVer=x.y.z (lấy từ dòng version: trong pubspec.yaml)
#endif
#define App "NeoBusiness"
#define Exe "NeoBusinessApp.exe"
#define Aumid "vn.neoworld.neobusiness.app"

[Setup]
AppId={{5B7E2C41-9A3D-4F6B-8C1E-2D0F7A6B3E95}
AppName={#App}
AppVersion={#AppVer}
AppVerName={#App} {#AppVer}
AppPublisher=NEOWORLD
AppCopyright=© NEOWORLD
UninstallDisplayName={#App} (app mới)
DefaultDirName={localappdata}\Programs\NeoBusinessApp
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\build\installer
OutputBaseFilename=NeoBusiness-Setup-{#AppVer}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#Exe}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; tự cập nhật chạy /VERYSILENT /CLOSEAPPLICATIONS: đóng app đang chạy để chép đè
CloseApplications=force
RestartApplications=no
VersionInfoVersion={#AppVer}
VersionInfoCompany=NEOWORLD
VersionInfoProductName={#App}
VersionInfoDescription=Bộ cài {#App}

[Languages]
Name: "vi"; MessagesFile: "Vietnamese.isl"

[Tasks]
Name: "desktopicon"; Description: "Tạo lối tắt trên màn hình"

[InstallDelete]
; giao diện đóng gói của bản trước (không phải dữ liệu người dùng: dữ liệu ở %APPDATA%\NEOWORLD\NeoBusiness)
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
; AUMID trên lối tắt: thông báo Windows (lib/notify.dart) hiện đúng tên và biểu tượng
Name: "{autoprograms}\{#App} (app mới)"; Filename: "{app}\{#Exe}"; AppUserModelID: "{#Aumid}"
Name: "{autodesktop}\{#App} (app mới)"; Filename: "{app}\{#Exe}"; AppUserModelID: "{#Aumid}"; Tasks: desktopicon

[Registry]
; mở app bằng link neobusiness://…
Root: HKCU; Subkey: "Software\Classes\neobusiness"; ValueType: string; ValueName: ""; ValueData: "URL:NeoBusiness"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\neobusiness"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\neobusiness\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\{#Exe}"",0"
Root: HKCU; Subkey: "Software\Classes\neobusiness\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#Exe}"" ""%1"""

[Run]
; không có skipifsilent: cập nhật im lặng xong thì app tự mở lại
Filename: "{app}\{#Exe}"; Description: "Mở {#App} ngay"; Flags: nowait postinstall
