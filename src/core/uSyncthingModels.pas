unit uSyncthingModels;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.JSON;

type
  // 设备连接状态
  TSTConnectionState = (csDisconnected, csConnecting, csConnected, csSyncing, csError);
  
  // 文件夹状态
  TSTFolderState = (fsIdle, fsScanning, fsSyncing, fsError, fsPaused);
  
  // Syncthing 设备
  TSTDevice = class
  private
    FDeviceID: string;
    FName: string;
    FAddresses: TArray<string>;
    FConnected: Boolean;
    FPaused: Boolean;
    FLastSeen: TDateTime;
    FConnectionState: TSTConnectionState;
    FCompression: string;
    FIntroducer: Boolean;
  public
    constructor Create;
    procedure LoadFromJSON(AJson: TJSONObject);
    function ToJSON: TJSONObject; overload;
    function ToJSON(const AAddresses: TArray<string>): TJSONObject; overload;
    
    property DeviceID: string read FDeviceID write FDeviceID;
    property Name: string read FName write FName;
    property Addresses: TArray<string> read FAddresses write FAddresses;
    property Connected: Boolean read FConnected write FConnected;
    property Paused: Boolean read FPaused write FPaused;
    property LastSeen: TDateTime read FLastSeen write FLastSeen;
    property ConnectionState: TSTConnectionState read FConnectionState write FConnectionState;
    property Compression: string read FCompression write FCompression;
    property Introducer: Boolean read FIntroducer write FIntroducer;
  end;
  
  // Syncthing 共享文件夹
  TSTFolder = class
  private
    FFolderID: string;
    FLabel: string;
    FPath: string;
    FDevices: TArray<string>;  // 共享给哪些设备
    FPaused: Boolean;
    FState: TSTFolderState;
    FGlobalBytes: Int64;
    FLocalBytes: Int64;
    FNeedBytes: Int64;
    FCompletion: Double;
  public
    constructor Create;
    procedure LoadFromJSON(AJson: TJSONObject);
    function ToJSON: TJSONObject;
    
    property FolderID: string read FFolderID write FFolderID;
    property DisplayLabel: string read FLabel write FLabel;
    property Path: string read FPath write FPath;
    property Devices: TArray<string> read FDevices write FDevices;
    property Paused: Boolean read FPaused write FPaused;
    property State: TSTFolderState read FState write FState;
    property GlobalBytes: Int64 read FGlobalBytes write FGlobalBytes;
    property LocalBytes: Int64 read FLocalBytes write FLocalBytes;
    property NeedBytes: Int64 read FNeedBytes write FNeedBytes;
    property Completion: Double read FCompletion write FCompletion;
  end;
  
  // 系统状态
  TSTSystemStatus = class
  private
    FMyID: string;
    FStartTime: TDateTime;
    FUptime: Int64;
    FVersion: string;
    FNumDevices: Integer;
    FNumFolders: Integer;
  public
    procedure LoadFromJSON(AJson: TJSONObject);
    
    property MyID: string read FMyID;
    property StartTime: TDateTime read FStartTime;
    property Uptime: Int64 read FUptime;
    property Version: string read FVersion;
    property NumDevices: Integer read FNumDevices;
    property NumFolders: Integer read FNumFolders;
  end;
  
  // 文件夹状态详情
  TSTFolderStatus = class
  private
    FFolderID: string;
    FGlobalFiles: Integer;
    FGlobalBytes: Int64;
    FLocalFiles: Integer;
    FLocalBytes: Int64;
    FNeedFiles: Integer;
    FNeedBytes: Int64;
    FState: string;
    FStateChanged: TDateTime;
  public
    procedure LoadFromJSON(AJson: TJSONObject);
    
    property FolderID: string read FFolderID;
    property GlobalFiles: Integer read FGlobalFiles;
    property GlobalBytes: Int64 read FGlobalBytes;
    property LocalFiles: Integer read FLocalFiles;
    property LocalBytes: Int64 read FLocalBytes;
    property NeedFiles: Integer read FNeedFiles;
    property NeedBytes: Int64 read FNeedBytes;
    property State: string read FState;
    property StateChanged: TDateTime read FStateChanged;
  end;
  
  // Syncthing 事件
  TSTEvent = class
  private
    FID: Int64;
    FEventType: string;
    FTime: TDateTime;
    FData: TJSONObject;
    FOwnsData: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure LoadFromJSON(AJson: TJSONObject);
    procedure CopyFrom(ASource: TSTEvent);
    
    property ID: Int64 read FID write FID;
    property EventType: string read FEventType write FEventType;
    property Time: TDateTime read FTime write FTime;
    property Data: TJSONObject read FData write FData;
    property OwnsData: Boolean read FOwnsData write FOwnsData;
  end;
  
  // 事件类型常量
  TSTEventTypes = class
  public const
    // 设备事件
    DeviceConnected = 'DeviceConnected';
    DeviceDisconnected = 'DeviceDisconnected';
    DevicePaused = 'DevicePaused';
    DeviceResumed = 'DeviceResumed';
    // 文件夹事件
    FolderCompletion = 'FolderCompletion';
    FolderScanProgress = 'FolderScanProgress';
    FolderSummary = 'FolderSummary';
    FolderPaused = 'FolderPaused';
    FolderResumed = 'FolderResumed';
    // 同步事件
    ItemStarted = 'ItemStarted';
    ItemFinished = 'ItemFinished';
    // 状态事件
    StateChanged = 'StateChanged';
    ConfigSaved = 'ConfigSaved';
  end;

implementation

uses
  System.DateUtils;

{ TSTDevice }

constructor TSTDevice.Create;
begin
  inherited;
  FConnected := False;
  FPaused := False;
  FConnectionState := csDisconnected;
end;

procedure TSTDevice.LoadFromJSON(AJson: TJSONObject);
var
  AddrArray: TJSONArray;
  I: Integer;
begin
  if AJson = nil then Exit;
  
  FDeviceID := AJson.GetValue<string>('deviceID', '');
  FName := AJson.GetValue<string>('name', '');
  FPaused := AJson.GetValue<Boolean>('paused', False);
  FCompression := AJson.GetValue<string>('compression', '');
  FIntroducer := AJson.GetValue<Boolean>('introducer', False);

  AddrArray := AJson.GetValue<TJSONArray>('addresses');
  if Assigned(AddrArray) then
  begin
    SetLength(FAddresses, AddrArray.Count);
    for I := 0 to AddrArray.Count - 1 do
      FAddresses[I] := AddrArray.Items[I].Value;
  end;
end;

function TSTDevice.ToJSON: TJSONObject;
begin
  Result := ToJSON(FAddresses);
end;

function TSTDevice.ToJSON(const AAddresses: TArray<string>): TJSONObject;
var
  AddrArray: TJSONArray;
  Addr: string;
begin
  Result := TJSONObject.Create;
  Result.AddPair('deviceID', FDeviceID);
  Result.AddPair('name', FName);
  Result.AddPair('paused', TJSONBool.Create(FPaused));
  Result.AddPair('compression', FCompression);
  Result.AddPair('introducer', TJSONBool.Create(FIntroducer));

  AddrArray := TJSONArray.Create;
  for Addr in AAddresses do
    AddrArray.Add(Addr);
  Result.AddPair('addresses', AddrArray);
end;

{ TSTFolder }

constructor TSTFolder.Create;
begin
  inherited;
  FPaused := False;
  FState := fsIdle;
  FCompletion := 0;
end;

procedure TSTFolder.LoadFromJSON(AJson: TJSONObject);
var
  DevArray: TJSONArray;
  DevObj: TJSONObject;
  I: Integer;
begin
  if AJson = nil then Exit;
  
  FFolderID := AJson.GetValue<string>('id', '');
  FLabel := AJson.GetValue<string>('label', FFolderID);
  FPath := AJson.GetValue<string>('path', '');
  FPaused := AJson.GetValue<Boolean>('paused', False);
  
  DevArray := AJson.GetValue<TJSONArray>('devices');
  if Assigned(DevArray) then
  begin
    SetLength(FDevices, DevArray.Count);
    for I := 0 to DevArray.Count - 1 do
    begin
      DevObj := DevArray.Items[I] as TJSONObject;
      FDevices[I] := DevObj.GetValue<string>('deviceID', '');
    end;
  end;
end;

function TSTFolder.ToJSON: TJSONObject;
var
  DevArray: TJSONArray;
  DevID: string;
  DevObj: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', FFolderID);
  Result.AddPair('label', FLabel);
  Result.AddPair('path', FPath);
  Result.AddPair('paused', TJSONBool.Create(FPaused));
  
  DevArray := TJSONArray.Create;
  for DevID in FDevices do
  begin
    DevObj := TJSONObject.Create;
    DevObj.AddPair('deviceID', DevID);
    DevArray.Add(DevObj);
  end;
  Result.AddPair('devices', DevArray);
end;

{ TSTSystemStatus }

procedure TSTSystemStatus.LoadFromJSON(AJson: TJSONObject);
begin
  if AJson = nil then Exit;
  
  FMyID := AJson.GetValue<string>('myID', '');
  FUptime := AJson.GetValue<Int64>('uptime', 0);
  FVersion := AJson.GetValue<string>('version', '');
end;

{ TSTFolderStatus }

procedure TSTFolderStatus.LoadFromJSON(AJson: TJSONObject);
begin
  if AJson = nil then Exit;
  
  FGlobalFiles := AJson.GetValue<Integer>('globalFiles', 0);
  FGlobalBytes := AJson.GetValue<Int64>('globalBytes', 0);
  FLocalFiles := AJson.GetValue<Integer>('localFiles', 0);
  FLocalBytes := AJson.GetValue<Int64>('localBytes', 0);
  FNeedFiles := AJson.GetValue<Integer>('needFiles', 0);
  FNeedBytes := AJson.GetValue<Int64>('needBytes', 0);
  FState := AJson.GetValue<string>('state', 'idle');
end;

{ TSTEvent }

constructor TSTEvent.Create;
begin
  inherited;
  FData := nil;
  FOwnsData := True;
end;

destructor TSTEvent.Destroy;
begin
  if FOwnsData then
    FreeAndNil(FData);
  inherited;
end;

procedure TSTEvent.CopyFrom(ASource: TSTEvent);
begin
  FID := ASource.ID;
  FEventType := ASource.EventType;
  FTime := ASource.Time;
  FOwnsData := True;
  if Assigned(ASource.Data) then
    FData := ASource.Data.Clone as TJSONObject
  else
    FData := nil;
end;

procedure TSTEvent.LoadFromJSON(AJson: TJSONObject);
var
  DataValue: TJSONValue;
begin
  if AJson = nil then Exit;
  
  FID := AJson.GetValue<Int64>('id', 0);
  FEventType := AJson.GetValue<string>('type', '');
  
  DataValue := AJson.GetValue('data');
  if Assigned(DataValue) and (DataValue is TJSONObject) then
    FData := TJSONObject(DataValue.Clone);
end;

end.
