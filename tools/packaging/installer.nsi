; Windows installer for Farther. Installs for the current user, no administrator rights needed.
; Built by tools/package.sh:  makensis -DVERSION=1.0.0 -DSRC=<folder> -DOUT=<setup.exe> installer.nsi
; The game's updater (game/update/update_windows.gd) starts it with /S, for no window, and /RESTART, to start the
; game afterwards, and names the folder the game is in with FARTHER_FOLDER.
; The new files are unpacked into a folder of their own first and then change places with the old ones, which come
; back if anything goes wrong. So a full disk or a file in use leaves the old version as it was.
Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"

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

Var Update ; 1 when the game's updater started this
Var Restart ; 1 to start the game when done
Var Tries
Var File
Var Name

Function .onInit
  StrCpy $Update 0
  StrCpy $Restart 0
  ${If} ${Silent}
    ReadEnvStr $0 "FARTHER_FOLDER"
    ${If} $0 != ""
    ${AndIf} ${FileExists} "$0\Uninstall.exe"
      StrCpy $INSTDIR $0
      StrCpy $Update 1
    ${EndIf}
    ${GetParameters} $0
    ClearErrors
    ${GetOptions} $0 "/RESTART" $1
    ${IfNot} ${Errors}
      StrCpy $Restart 1
    ${EndIf}
  ${EndIf}
FunctionEnd

; A program that is running cannot be opened for writing. Waits two minutes for it, or asks when there is a window.
Function WaitForGame
  StrCpy $Tries 0
  ${While} ${FileExists} "$INSTDIR\Farther.exe"
    ClearErrors
    FileOpen $File "$INSTDIR\Farther.exe" a
    ${IfNot} ${Errors}
      FileClose $File
      ${Break}
    ${EndIf}
    IntOp $Tries $Tries + 1
    ${If} $Tries > 240
      StrCpy $Restart 0
      Abort "Farther is still running."
    ${EndIf}
    ${IfNot} ${Silent}
      MessageBox MB_RETRYCANCEL|MB_ICONINFORMATION "Please close Farther first." IDRETRY +2
      Abort "Farther is still running."
    ${EndIf}
    Sleep 500
  ${EndWhile}
FunctionEnd

; The first thing left in the folder on the stack, into $Name; empty when there is nothing.
Function FirstIn
  Pop $Name
  FindFirst $File $Name "$Name\*.*"
  again:
    StrCmp $Name "." next
    StrCmp $Name ".." next found
  next:
    FindNext $File $Name
    Goto again
  found:
    FindClose $File
FunctionEnd

; Puts the old files back where they were.
Function PutBack
  ${Do}
    Push "$INSTDIR\old-version"
    Call FirstIn
    ${If} $Name == ""
      ${Break}
    ${EndIf}
    Delete "$INSTDIR\$Name"
    ClearErrors
    Rename "$INSTDIR\old-version\$Name" "$INSTDIR\$Name"
  ${LoopUntil} ${Errors}
FunctionEnd

Function .onInstSuccess
  ${If} $Restart = 1
    Exec '"$INSTDIR\Farther.exe"'
  ${EndIf}
FunctionEnd

Function .onInstFailed
  SetOutPath "$TEMP"
  RMDir /r "$INSTDIR\new-version"
  SetErrorLevel 2
  ${If} $Restart = 1 ; the old version, which says that the update did not work
    Exec '"$INSTDIR\Farther.exe"'
  ${EndIf}
FunctionEnd

Section "Farther"
  Call WaitForGame
  RMDir /r "$INSTDIR\new-version"
  ClearErrors
  SetOutPath "$INSTDIR\new-version"
  File /r "${SRC}\*.*"
  ${If} ${Errors}
    Abort "The new files could not be written."
  ${EndIf}
  SetOutPath "$INSTDIR"
  RMDir /r "$INSTDIR\old-version"
  CreateDirectory "$INSTDIR\old-version"
  ${Do}
    Push "$INSTDIR\new-version"
    Call FirstIn
    ${If} $Name == ""
      ${Break}
    ${EndIf}
    ClearErrors
    ${If} ${FileExists} "$INSTDIR\$Name"
      Rename "$INSTDIR\$Name" "$INSTDIR\old-version\$Name"
    ${EndIf}
    ${IfNot} ${Errors}
      Rename "$INSTDIR\new-version\$Name" "$INSTDIR\$Name"
    ${EndIf}
    ${If} ${Errors}
      Call PutBack
      Abort "A file of the old version is in use."
    ${EndIf}
  ${Loop}
  RMDir "$INSTDIR\new-version"
  RMDir /r "$INSTDIR\old-version"
  WriteRegStr HKCU "Software\Farther" "InstallDir" "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\Farther"
  CreateShortcut "$SMPROGRAMS\Farther\Farther.lnk" "$INSTDIR\Farther.exe"
  CreateShortcut "$SMPROGRAMS\Farther\Read me first.lnk" "$INSTDIR\READ-ME-FIRST.txt"
  CreateShortcut "$SMPROGRAMS\Farther\Uninstall Farther.lnk" "$INSTDIR\Uninstall.exe"
  ${If} $Update = 0 ; an update does not bring back a shortcut that was thrown away
    CreateShortcut "$DESKTOP\Farther.lnk" "$INSTDIR\Farther.exe"
  ${EndIf}
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "DisplayName" "Farther"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "Publisher" "Yogesh (yogeshdesign.com)"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Farther" "URLInfoAbout" "https://yogeshdesign.com"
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
