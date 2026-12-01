; ملف تثبيت «قارئ الملفات» لويندوز (Inno Setup)
#define AppName "قارئ الملفات"
#define AppVersion GetEnv("QAREE_VERSION")
#define BuildDir GetEnv("QAREE_BUILD_DIR")

[Setup]
AppId={{E5CF9B4A-AAAB-417B-AFFD-F61FA179395A}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=MR-Gomaa
AppPublisherURL=https://m-goma.github.io/qaree-pdf/
DefaultDirName={autopf}\Qaree
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\..\build\installer
OutputBaseFilename=Qaree-Setup-{#AppVersion}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\qaree_pdf.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
ChangesAssociations=yes

[Languages]
Name: "arabic"; MessagesFile: "Arabic.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\qaree_pdf.exe"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\qaree_pdf.exe"; Tasks: desktopicon

[Registry]
; يظهر البرنامج في «فتح باستخدام» لهذه الملفات دون تغيير البرنامج الافتراضي
Root: HKA; Subkey: "Software\Classes\Qaree.Document"; ValueType: string; ValueData: "{#AppName}"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Qaree.Document\DefaultIcon"; ValueType: string; ValueData: "{app}\qaree_pdf.exe,0"
Root: HKA; Subkey: "Software\Classes\Qaree.Document\shell\open\command"; ValueType: string; ValueData: """{app}\qaree_pdf.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\.pdf\OpenWithProgids"; ValueType: string; ValueName: "Qaree.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\.docx\OpenWithProgids"; ValueType: string; ValueName: "Qaree.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\.xlsx\OpenWithProgids"; ValueType: string; ValueName: "Qaree.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\.pptx\OpenWithProgids"; ValueType: string; ValueName: "Qaree.Document"; ValueData: ""; Flags: uninsdeletevalue

[Run]
Filename: "{app}\qaree_pdf.exe"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
