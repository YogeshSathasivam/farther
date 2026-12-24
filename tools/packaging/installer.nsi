; Windows installer for Farther. Installs for the current user, no administrator rights needed.
; Built by tools/package.sh:  makensis -DVERSION=1.0.0 -DSRC=<folder> -DOUT=<setup.exe> installer.nsi
Unicode true
!include "MUI2.nsh"

Name "Farther"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\Farther"
InstallDirRegKey HKCU "Software\Farther" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma

!define MUI_ICON "${ICON}"
!define MUI_UNICON "${ICON}"
!define MUI_FINISHPAGE_RUN "$INSTDIR\Farther.exe"
!define MUI_FINISHPAGE_SHOWREADME "$INSTDIR\READ-ME-FIRST.txt"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_LICENSE "${SRC}\LICENSE.txt"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Section "Farther"
  SetOutPath "$INSTDIR"
  File /r "${SRC}\*.*"
  WriteRegStr HKCU "Software\Farther" "InstallDir" "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\Farther"
  CreateShortcut "$SMPROGRAMS\Farther\Farther.lnk" "$INSTDIR\Farther.exe"
  CreateShortcut "$SMPROGRAMS\Farther\Read me first.lnk" "$INSTDIR\READ-ME-FIRST.txt"
  CreateShortcut "$SMPROGRAMS\Farther\Uninstall Farther.lnk" "$INSTDIR\Uninstall.exe"
  CreateShortcut "$DESKTOP\Farther.lnk" "$INSTDIR\Farther.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "DisplayName" "Farther"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "DisplayIcon" "$INSTDIR\Farther.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "UninstallString" "$\"$INSTDIR\Uninstall.exe$\""
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "NoRepair" 1
SectionEnd

; Settings and trip records under %APPDATA% are left alone, so a reinstall keeps them.
Section "Uninstall"
  Delete "$DESKTOP\Farther.lnk"
  RMDir /r "$SMPROGRAMS\Farther"
  RMDir /r "$INSTDIR"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther"
  DeleteRegKey HKCU "Software\Farther"
SectionEnd
