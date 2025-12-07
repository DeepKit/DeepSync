unit uDialogUtils;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN IMPLICIT_STRING_CAST_LOSS OFF}

interface

{$IFDEF MSWINDOWS}
function BrowseForFolder(const ATitle: string): string;
{$ENDIF}

implementation

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows, Winapi.ShlObj, Winapi.ActiveX;

function BrowseForFolder(const ATitle: string): string;
var
  BrowseInfo: TBrowseInfo;
  ItemIDList: PItemIDList;
  DisplayName: array[0..MAX_PATH] of Char;
  PathBuf: array[0..MAX_PATH] of Char;
begin
  Result := '';
  FillChar(BrowseInfo, SizeOf(BrowseInfo), 0);
  BrowseInfo.hwndOwner := 0;
  BrowseInfo.pszDisplayName := @DisplayName[0];
  BrowseInfo.lpszTitle := PChar(ATitle);
  BrowseInfo.ulFlags := BIF_RETURNONLYFSDIRS or BIF_NEWDIALOGSTYLE;
  
  CoInitialize(nil);
  try
    ItemIDList := SHBrowseForFolder(BrowseInfo);
    if ItemIDList <> nil then
    begin
      if SHGetPathFromIDList(ItemIDList, PathBuf) then
        Result := PathBuf;
      CoTaskMemFree(ItemIDList);
    end;
  finally
    CoUninitialize;
  end;
end;
{$ENDIF}

end.
