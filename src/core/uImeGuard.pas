unit uImeGuard;

{ WO-20261031-IME-GUARD：极品输入法启动守卫。

  背景（WO-20261028-CRASH-013 结案口径，minidump 已钉死）：第三方输入法
  jpTSF.ime v1.0.1.0 的 DllMain 在 loader lock 下空指针（+0x86180 读 [0x36]），
  由窗口焦点关联（imm32!ImmSetActiveContext → msctf!CtfImeAssociateFocus）
  懒加载 TIP 时触发；1.4s 后其自身 SEH 展开代码在分派中二次撞堆，进程必死。
  任何 Delphi GUI 进程无一幸免，我方处理器不在栈上，进程内无解。

  守卫策略：在 .dpr 最早处（任何窗口 / Application.Initialize / TSF 激活之前）
  读用户输入法列表注册表；命中即经进程外通道（Application 事件日志 + 指引文件 +
  notepad 打开）转达用户，然后以哨兵码退出。事件日志与 notepad 都是已实证的
  窗口态存活通道（notepad 载入 jpTSF 后仍活，见 .tmp\wo013c\evidence\notepad_ime_control.csv）。

  R1.3 风险标注：HKCU\Control Panel\International\User Profile\<语言键> 的值名
  布局是用户级注册表结构，无官方文档承诺。布局失配时读取结果为空 → 不拦截，
  保持崩溃前现状；不做 Windows 版本分支猜测。 }

interface

uses
  System.SysUtils,
  Winapi.Windows;

type
  IUserProfileTipNamesReader = interface
    ['{7E1F8C64-9A2B-4D5E-8C3F-1B2A4D6E9F01}']
    { 返回用户输入法列表全部值名；键不存在或读取失败返回空数组（= 不拦截）。
      三态由此表达：命中（含目标 CLSID）/ 未命中（有值名无 CLSID）/ 键不存在（空）。 }
    function ReadTipValueNames: TArray<string>;
  end;

  TImeGuard = class
  public const
    { 哨兵退出码 0xC0130013（013 呼应 WO-20261028-CRASH-013）。任何未来看护 /
      自动更新组件读到它：不得重启循环——用户提示已由守卫本体经进程外通道投递。 }
    SentinelExitCode = DWORD($C0130013);
    /// 极品输入法 TIP CLSID（HKLM\SOFTWARE\Microsoft\CTF\TIP 注册在案）
    BlockedTipClsId = '{5FD2D631-CD1C-4BE8-83E4-285F63AA58F6}';
    /// Application 事件日志来源（未注册来源也可落盘，插入字符串保留完整文案）
    EventSource = 'DeepSync-ImeGuard';
    /// 指引文件名（固定路径 <exe>\data\ 下，与 CrashDumper 的 data\crash 同约定）
    GuidanceFileName = 'DeepSync-输入法冲突-无法启动指引.txt';
  public
    /// 值名是否命中目标 TIP（大小写不敏感子串匹配）。
    class function MatchesBlockedTip(const AValueName: string): Boolean; static;
    /// 检测主入口：注入读取器以便三态单测。键不存在/读取失败一律 False。
    class function DetectBlockedTip(
      AReader: IUserProfileTipNamesReader): Boolean; static;
    /// 真注册表读取器（HKCU 用户输入法列表）。
    class function CreateDefaultReader: IUserProfileTipNamesReader; static;
    /// 指引文案（纯函数，单测锁定要素）。
    class function BuildGuidanceText: string; static;
    /// 写指引文件到指定目录（UTF-8 带 BOM），返回实际路径；失败返回 ''。
    class function WriteGuidanceFileTo(const ADir: string): string; static;
    /// 默认落盘目录：%LOCALAPPDATA%\DeepSync。守卫运行于 DeepBase root 解析
    /// 之前，不与 data\ 布局耦合（这是它独立成目录的原因，不是遗忘）。
    class function DefaultGuidanceDir: string; static;
    /// 守卫主入口：命中 → 事件日志 + 指引文件 + notepad 打开，返回 True；
    /// 未命中返回 False 且零副作用。.dpr 最早处调用。
    class function ShouldBlock: Boolean; static;
    /// .dpr 入口：ShouldBlock 则以哨兵码 ExitProcess（守卫路径不进任何
    /// finalization，进程此刻尚未初始化任何框架）。
    class procedure CheckAndExit; static;
  end;

implementation

uses
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  // System.Win.Registry 仅供事件源注册（纯写键）；值名枚举必须走 WinAPI，
  // 见 TRegistryTipNamesReader.CollectValueNames 的注释。
  System.Win.Registry;

type
  TRegistryTipNamesReader = class(TInterfacedObject, IUserProfileTipNamesReader)
  public
    function ReadTipValueNames: TArray<string>;
  end;

{ TRegistryTipNamesReader }

function TRegistryTipNamesReader.ReadTipValueNames: TArray<string>;
var
  LAll: TList<string>;

  { 枚举一个已打开键的全部值名。直接走 WinAPI 而不用 TRegistry.GetValueNames：
    2026-10-31 实测（ImeGuardProbe.dpr，本机）TRegistry 只枚举出短值名，
    69 字符的 0804:TIP-CLSID+Profile-CLSID 长值名被静默跳过（同键 .NET 与
    reg query 均可见全部 4 个值）——守卫因此永远拦不住。以 RegQueryInfoKeyW
    给出的最长值名长度作缓冲上限，逐项 RegEnumValueW。 }
  procedure CollectValueNames(const AKey: HKEY);
  var
    LCount, LMaxNameLen, LLen, I: DWORD;
    LBuf: TArray<Char>;
  begin
    LCount := 0;
    LMaxNameLen := 0;
    if RegQueryInfoKeyW(AKey, nil, nil, nil, nil, nil, nil, @LCount,
      @LMaxNameLen, nil, nil, nil) <> ERROR_SUCCESS then
      Exit;
    SetLength(LBuf, LMaxNameLen + 1);
    for I := 0 to LCount - 1 do
    begin
      LLen := DWORD(Length(LBuf));
      if RegEnumValueW(AKey, I, @LBuf[0], LLen, nil, nil, nil, nil) = ERROR_SUCCESS then
        LAll.Add(PChar(@LBuf[0]));
    end;
  end;

  procedure CollectIntoList;
  var
    LRoot, LSub: HKEY;
    LSubKeys, LMaxSubLen, LLen, I: DWORD;
    LBuf: TArray<Char>;
  begin
    // 键不存在（非 ERROR_SUCCESS）与无子键都走这里的空手而归路径
    if RegOpenKeyExW(HKEY_CURRENT_USER,
      'Control Panel\International\User Profile', 0, KEY_READ, LRoot)
      <> ERROR_SUCCESS then
      Exit;
    try
      LSubKeys := 0;
      LMaxSubLen := 0;
      if RegQueryInfoKeyW(LRoot, nil, nil, nil, @LSubKeys, @LMaxSubLen,
        nil, nil, nil, nil, nil, nil) <> ERROR_SUCCESS then
        Exit;
      SetLength(LBuf, LMaxSubLen + 1);
      for I := 0 to LSubKeys - 1 do
      begin
        LLen := DWORD(Length(LBuf));
        if RegEnumKeyW(LRoot, I, @LBuf[0], LLen) <> ERROR_SUCCESS then
          Continue;
        if RegOpenKeyExW(LRoot, PChar(@LBuf[0]), 0, KEY_READ, LSub)
          <> ERROR_SUCCESS then
          Continue;
        try
          CollectValueNames(LSub);
        finally
          RegCloseKey(LSub);
        end;
      end;
    finally
      RegCloseKey(LRoot);
    end;
  end;

begin
  // 三态中的"键不存在/失败"归并为空数组：任何异常都不升级为拦截（R1.3，
  // 禁止过度兜底）。列表为用户级布局，机器差异只允许表现为"不拦截"。
  Result := nil;
  LAll := TList<string>.Create;
  try
    try
      CollectIntoList;
      Result := LAll.ToArray;
    except
      Result := nil;
    end;
  finally
    LAll.Free;
  end;
end;

{ TImeGuard }

class function TImeGuard.MatchesBlockedTip(const AValueName: string): Boolean;
begin
  // CLSID 仅含十六进制与连字符，大小写不敏感匹配；值名形如
  // 0804:{TIP-CLSID}{Profile-CLSID}，子串定位 TIP 段即可，不解析结构。
  Result := Pos(string(BlockedTipClsId).ToUpper, AValueName.ToUpper) > 0;
end;

class function TImeGuard.DetectBlockedTip(
  AReader: IUserProfileTipNamesReader): Boolean;
var
  LName: string;
begin
  Result := False;
  if AReader = nil then
    Exit;
  for LName in AReader.ReadTipValueNames do
    if MatchesBlockedTip(LName) then
      Exit(True);
end;

class function TImeGuard.CreateDefaultReader: IUserProfileTipNamesReader;
begin
  Result := TRegistryTipNamesReader.Create;
end;

class function TImeGuard.BuildGuidanceText: string;
begin
  Result :=
    'DeepSync 无法在装有「极品输入法」的这台电脑上启动' + sLineBreak +
    sLineBreak +
    '原因：第三方输入法「极品输入法」的核心文件 jpTSF.ime 自身存在缺陷' + sLineBreak +
    '（进程加载它时在其初始化代码内崩溃）。该缺陷在 DeepSync 之外同样存在，' + sLineBreak +
    '与 DeepSync 版本无关，DeepSync 也无法在自己内部绕过它。' + sLineBreak +
    sLineBreak +
    '处理步骤（移除该输入法后即可正常使用 DeepSync）：' + sLineBreak +
    '  1. 打开 Windows 设置 → 时间和语言 → 语言和区域；' + sLineBreak +
    '  2. 找到「中文(简体)」，点右侧「…」→ 语言选项；' + sLineBreak +
    '  3. 在「键盘/输入法」列表中找到「极品输入法」，点「…」→ 删除；' + sLineBreak +
    '  4. 重新启动 DeepSync。' + sLineBreak +
    sLineBreak +
    '本指引由 DeepSync 启动守卫生成（工单 WO-20261031-DeepSync-IME-GUARD，' + sLineBreak +
    '依据 WO-20261028-CRASH-013 结案结论）。事件日志来源：' + string(EventSource) + '。' + sLineBreak;
end;

class function TImeGuard.DefaultGuidanceDir: string;
begin
  // 与 CrashDumper 的 <exe>\data\crash 同一落盘约定：守卫运行于 DeepBase root
  // 解析之前，不依赖任何用户级目录（2026-10-31 实测：受控环境下 Delphi 进程对
  // %LOCALAPPDATA% 的创建会被拒，exe 同级 data\ 是本产品已验证的可写位置）。
  Result := TPath.Combine(ExtractFilePath(ParamStr(0)), 'data');
end;

class function TImeGuard.WriteGuidanceFileTo(const ADir: string): string;
begin
  Result := '';
  try
    if ADir = '' then
      Exit;
    if not TDirectory.Exists(ADir) then
      TDirectory.CreateDirectory(ADir);
    Result := TPath.Combine(ADir, string(GuidanceFileName));
    // TEncoding.UTF8 自带 BOM，记事本按 UTF-8 渲染中文指引
    TFile.WriteAllText(Result, BuildGuidanceText, TEncoding.UTF8);
  except
    Result := '';
  end;
end;

class function TImeGuard.ShouldBlock: Boolean;
var
  LFile: string;
  LReg: TRegistry;
  LEvSrc: THandle;
  LStrings: array[0..0] of PChar;
begin
  Result := DetectBlockedTip(CreateDefaultReader);
  if not Result then
    Exit;

  // 1) Application 事件日志（一次性，机器可读标记）。来源注册需管理员，
  //    失败不影响 ReportEvent：事件仍会落盘（查看器显示"描述无法找到"包装，
  //    完整文案在插入字符串/详细信息里）。
  try
    LReg := TRegistry.Create(KEY_WRITE);
    try
      LReg.RootKey := HKEY_LOCAL_MACHINE;
      if LReg.OpenKey('SYSTEM\CurrentControlSet\Services\EventLog\Application\' +
        string(EventSource), True) then
      try
        // EventLogMessages.dll 按 %1 原样渲染插入字符串（标准做法）
        LReg.WriteString('EventMessageFile',
          'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\EventLogMessages.dll');
        LReg.WriteInteger('TypesSupported', 7);
      finally
        LReg.CloseKey;
      end;
    finally
      LReg.Free;
    end;
  except
    // 无管理员权限属常态，吞掉（R1.3 降级原则）
  end;
  try
    LEvSrc := RegisterEventSource(nil, PChar(string(EventSource)));
    if LEvSrc <> 0 then
    try
      LStrings[0] := PChar(BuildGuidanceText);
      ReportEvent(LEvSrc, EVENTLOG_ERROR_TYPE, 0, 1, nil, 1, 0, @LStrings[0], nil);
    finally
      DeregisterEventSource(LEvSrc);
    end;
  except
    // 事件日志是冗余通道，失败不阻断哨兵退出
  end;

  // 2) 指引文件（固定路径，唯一权威文案载体）
  LFile := WriteGuidanceFileTo(DefaultGuidanceDir);

  // 3) notepad 打开指引（实证存活通道：notepad 载入 jpTSF.ime 后仍活）。
  //    用 CreateProcess 而非 ShellExecute：此处先于 Application 的 COM 初始化，
  //    CreateProcess 不依赖 COM。失败（找不到 notepad 等）仅丢失弹窗通道，
  //    文件与事件日志仍在。
  if LFile <> '' then
  try
    var LSI: TStartupInfo;
    var LPI: TProcessInformation;
    ZeroMemory(@LSI, SizeOf(LSI));
    LSI.cb := SizeOf(LSI);
    ZeroMemory(@LPI, SizeOf(LPI));
    var LCmd := '"' + GetEnvironmentVariable('WINDIR') +
      '\System32\notepad.exe" "' + LFile + '"';
    if CreateProcess(nil, PChar(LCmd), nil, nil, False, 0, nil, nil, LSI, LPI) then
    begin
      CloseHandle(LPI.hProcess);
      CloseHandle(LPI.hThread);
    end;
  except
    // 同上：进程外提示通道冗余，失败不阻断哨兵退出
  end;
end;

class procedure TImeGuard.CheckAndExit;
begin
  if ShouldBlock then
    ExitProcess(SentinelExitCode);
end;

end.
